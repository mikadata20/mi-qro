import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:recite_quran/recite_quran.dart';

const int _u32Mask = 0xFFFFFFFF;
const int _u32SignBit = 0x80000000;

int _loMaskForBits(int bitCount) {
  if (bitCount <= 0) return 0;
  if (bitCount >= 32) return _u32Mask;
  if (bitCount == 31) return 0x7FFFFFFF;
  return (1 << bitCount) - 1;
}

int _singleBitMask(int bitOffset) {
  if (bitOffset < 0 || bitOffset >= 32) return 0;
  if (bitOffset == 31) return _u32SignBit;
  return 1 << bitOffset;
}

/// Web-safe implementation of [findNearMatches] that never instantiates
/// [Uint64List] or relies on 64-bit integer bit-shifts (both of which fail or
/// overflow under `dart2js` JavaScript compilation).
///
/// For queries of length <= 64, splits Myers' 64-bit bit-parallel state into
/// paired unsigned 32-bit halves (`lo` = bits 0..31, `hi` = bits 32..63) stored
/// in [Uint32List]. For longer queries (> 64), falls back to O(n*m) DP.
List<FuzzyMatch> findNearMatchesWebSafe(
  String query,
  String text,
  int maxDist,
) {
  final int n = query.length;
  final int m = text.length;

  if (n == 0 || m == 0 || maxDist < 0) return const [];

  if (n <= 64) {
    return _bitParallelSearch2x32(query, text, maxDist);
  }
  return _dpSearchWebSafe(query, text, maxDist);
}

int _refineMatchStart2x32(
  List<int> queryUnits,
  List<int> textUnits,
  int endIdx,
  int maxDist,
) {
  final int n = queryUnits.length;
  final int winLen = (endIdx < n + maxDist + 4) ? endIdx : n + maxDist + 4;

  final Uint32List charLo = Uint32List(2048);
  final Uint32List charHi = Uint32List(2048);
  for (int i = 0; i < n; i++) {
    final int c = queryUnits[n - 1 - i];
    if (c < 2048) {
      if (i < 32) {
        charLo[c] |= _singleBitMask(i);
      } else {
        charHi[c] |= _singleBitMask(i - 32);
      }
    }
  }

  final int loBits = n < 32 ? n : 32;
  final int hiBits = n > 32 ? n - 32 : 0;
  final int fullLo = _loMaskForBits(loBits);
  final int fullHi = _loMaskForBits(hiBits);
  final bool topInHi = n > 32;
  final int topMask = topInHi ? _singleBitMask(n - 33) : _singleBitMask(n - 1);

  int vpLo = fullLo;
  int vpHi = fullHi;
  int vnLo = 0;
  int vnHi = 0;
  int currDist = n;
  int bestDist = 999;
  int bestLen = n;

  for (int k = 0; k < winLen; k++) {
    final int code = textUnits[endIdx - 1 - k];
    final int pmLo = code < 2048 ? charLo[code] : 0;
    final int pmHi = code < 2048 ? charHi[code] : 0;

    final int xLo = pmLo | vnLo;
    final int xHi = pmHi | vnHi;

    final int sumLo = (pmLo & vpLo) + vpLo;
    final int carry = sumLo > _u32Mask ? 1 : 0;
    final int sumLo32 = sumLo & _u32Mask;
    final int sumHi = ((pmHi & vpHi) + vpHi + carry) & _u32Mask;

    final int d0Lo = (sumLo32 ^ vpLo) | xLo;
    final int d0Hi = (sumHi ^ vpHi) | xHi;

    final int hnLo = vpLo & d0Lo;
    final int hnHi = vpHi & d0Hi;

    int hpLo = vnLo | (~(vpLo | d0Lo) & fullLo);
    int hpHi = vnHi | (~(vpHi | d0Hi) & fullHi);

    if (topInHi) {
      if ((hpHi & topMask) != 0) currDist++;
      if ((hnHi & topMask) != 0) currDist--;
    } else {
      if ((hpLo & topMask) != 0) currDist++;
      if ((hnLo & topMask) != 0) currDist--;
    }

    final int hpCarry = (hpLo & _u32SignBit) != 0 ? 1 : 0;
    hpLo = (hpLo << 1) & fullLo;
    hpHi = ((hpHi << 1) | hpCarry) & fullHi;

    final int hnCarry = (hnLo & _u32SignBit) != 0 ? 1 : 0;
    final int hnShiftedLo = (hnLo << 1) & fullLo;
    final int hnShiftedHi = ((hnHi << 1) | hnCarry) & fullHi;

    vpLo = (hnShiftedLo | (~(d0Lo | hpLo) & fullLo)) & fullLo;
    vpHi = (hnShiftedHi | (~(d0Hi | hpHi) & fullHi)) & fullHi;
    vnLo = hpLo & d0Lo;
    vnHi = hpHi & d0Hi;

    if (currDist <= maxDist && currDist <= bestDist) {
      bestDist = currDist;
      bestLen = k + 1;
    }
  }

  return endIdx - bestLen;
}

List<FuzzyMatch> _bitParallelSearch2x32(
  String query,
  String text,
  int maxDist,
) {
  final int n = query.length;
  final int m = text.length;
  if (n == 0 || m == 0) return const [];

  final List<int> queryUnits = query.codeUnits;
  final List<int> textUnits = text.codeUnits;

  final Uint32List charLo = Uint32List(2048);
  final Uint32List charHi = Uint32List(2048);
  for (int i = 0; i < n; i++) {
    final int code = queryUnits[i];
    if (code < 2048) {
      if (i < 32) {
        charLo[code] |= _singleBitMask(i);
      } else {
        charHi[code] |= _singleBitMask(i - 32);
      }
    }
  }

  final int loBits = n < 32 ? n : 32;
  final int hiBits = n > 32 ? n - 32 : 0;
  final int fullLo = _loMaskForBits(loBits);
  final int fullHi = _loMaskForBits(hiBits);
  final bool topInHi = n > 32;
  final int topMask = topInHi ? _singleBitMask(n - 33) : _singleBitMask(n - 1);

  int vpLo = fullLo;
  int vpHi = fullHi;
  int vnLo = 0;
  int vnHi = 0;
  int currDist = n;
  final List<FuzzyMatch> rawMatches = [];

  for (int j = 0; j < m; j++) {
    final int code = textUnits[j];
    final int pmLo = code < 2048 ? charLo[code] : 0;
    final int pmHi = code < 2048 ? charHi[code] : 0;

    final int xLo = pmLo | vnLo;
    final int xHi = pmHi | vnHi;

    final int sumLo = (pmLo & vpLo) + vpLo;
    final int carry = sumLo > _u32Mask ? 1 : 0;
    final int sumLo32 = sumLo & _u32Mask;
    final int sumHi = ((pmHi & vpHi) + vpHi + carry) & _u32Mask;

    final int d0Lo = (sumLo32 ^ vpLo) | xLo;
    final int d0Hi = (sumHi ^ vpHi) | xHi;

    final int hnLo = vpLo & d0Lo;
    final int hnHi = vpHi & d0Hi;

    int hpLo = vnLo | (~(vpLo | d0Lo) & fullLo);
    int hpHi = vnHi | (~(vpHi | d0Hi) & fullHi);

    if (topInHi) {
      if ((hpHi & topMask) != 0) currDist++;
      if ((hnHi & topMask) != 0) currDist--;
    } else {
      if ((hpLo & topMask) != 0) currDist++;
      if ((hnLo & topMask) != 0) currDist--;
    }

    final int hpCarry = (hpLo & _u32SignBit) != 0 ? 1 : 0;
    hpLo = (hpLo << 1) & fullLo;
    hpHi = ((hpHi << 1) | hpCarry) & fullHi;

    final int hnCarry = (hnLo & _u32SignBit) != 0 ? 1 : 0;
    final int hnShiftedLo = (hnLo << 1) & fullLo;
    final int hnShiftedHi = ((hnHi << 1) | hnCarry) & fullHi;

    vpLo = (hnShiftedLo | (~(d0Lo | hpLo) & fullLo)) & fullLo;
    vpHi = (hnShiftedHi | (~(d0Hi | hpHi) & fullHi)) & fullHi;
    vnLo = hpLo & d0Lo;
    vnHi = hpHi & d0Hi;

    if (currDist <= maxDist) {
      final int matchEnd = j + 1;
      rawMatches.add(
        FuzzyMatch(
          start: matchEnd - n > 0 ? matchEnd - n : 0,
          end: matchEnd,
          dist: currDist,
        ),
      );
    }
  }

  final List<FuzzyMatch> filtered = _filterOverlappingWebSafe(rawMatches);
  if (filtered.isEmpty) return const [];

  return filtered.map((match) {
    final int exactStart =
        _refineMatchStart2x32(queryUnits, textUnits, match.end, match.dist);
    return FuzzyMatch(start: exactStart, end: match.end, dist: match.dist);
  }).toList();
}

List<FuzzyMatch> _dpSearchWebSafe(String query, String text, int maxDist) {
  final List<FuzzyMatch> matches = [];
  final int n = query.length;
  final int m = text.length;

  Int32List prevDist = Int32List(n + 1);
  Int32List prevStart = Int32List(n + 1);
  Int32List currDist = Int32List(n + 1);
  Int32List currStart = Int32List(n + 1);

  for (int i = 0; i <= n; i++) {
    prevDist[i] = i;
    prevStart[i] = 0;
  }

  final List<int> queryUnits = query.codeUnits;
  final List<int> textUnits = text.codeUnits;

  for (int j = 1; j <= m; j++) {
    currDist[0] = 0;
    currStart[0] = j;

    final int textChar = textUnits[j - 1];

    for (int i = 1; i <= n; i++) {
      final int cost = queryUnits[i - 1] == textChar ? 0 : 1;

      final int replaceDist = prevDist[i - 1] + cost;
      final int replaceStart = prevStart[i - 1];

      final int deleteQueryDist = prevDist[i] + 1;
      final int deleteQueryStart = prevStart[i];

      final int insertQueryDist = currDist[i - 1] + 1;
      final int insertQueryStart = currStart[i - 1];

      int minDist = replaceDist;
      int bestStart = replaceStart;

      if (deleteQueryDist < minDist ||
          (deleteQueryDist == minDist && deleteQueryStart > bestStart)) {
        minDist = deleteQueryDist;
        bestStart = deleteQueryStart;
      }
      if (insertQueryDist < minDist ||
          (insertQueryDist == minDist && insertQueryStart > bestStart)) {
        minDist = insertQueryDist;
        bestStart = insertQueryStart;
      }

      currDist[i] = minDist;
      currStart[i] = bestStart;
    }

    if (currDist[n] <= maxDist) {
      matches.add(
        FuzzyMatch(
          start: currStart[n],
          end: j,
          dist: currDist[n],
        ),
      );
    }

    final Int32List tempDist = prevDist;
    prevDist = currDist;
    currDist = tempDist;

    final Int32List tempStart = prevStart;
    prevStart = currStart;
    currStart = tempStart;
  }

  return _filterOverlappingWebSafe(matches);
}

List<FuzzyMatch> _filterOverlappingWebSafe(List<FuzzyMatch> matches) {
  if (matches.isEmpty) return const [];

  matches.sort((a, b) {
    if (a.start != b.start) return a.start.compareTo(b.start);
    if (a.end != b.end) return a.end.compareTo(b.end);
    return a.dist.compareTo(b.dist);
  });

  final List<FuzzyMatch> filtered = [];
  FuzzyMatch current = matches[0];

  for (int i = 1; i < matches.length; i++) {
    final FuzzyMatch next = matches[i];
    if (next.start < current.end) {
      if (next.dist < current.dist) {
        current = next;
      } else if (next.dist == current.dist) {
        final int currentLen = current.end - current.start;
        final int nextLen = next.end - next.start;
        if (nextLen < currentLen) {
          current = next;
        }
      }
    } else {
      filtered.add(current);
      current = next;
    }
  }
  filtered.add(current);
  return filtered;
}

/// Web-safe counterpart to [PhoneticSearch] that decodes `ref_norm_ph.txt` and
/// `ph_index.npy` and searches using [findNearMatchesWebSafe].
class WebSafePhoneticSearch {
  late Uint16List _indexArray;
  late String _refPhNorm;
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;

  Future<void> load() async {
    if (_isLoaded) return;

    String refPhNorm;
    try {
      refPhNorm = await rootBundle.loadString(
        'packages/recite_quran/assets/model/ref_norm_ph.txt',
      );
    } catch (_) {
      refPhNorm = await rootBundle.loadString('assets/model/ref_norm_ph.txt');
    }

    ByteData npyData;
    try {
      npyData = await rootBundle.load(
        'packages/recite_quran/assets/model/ph_index.npy',
      );
    } catch (_) {
      npyData = await rootBundle.load('assets/model/ph_index.npy');
    }

    loadFromData(refPhNorm, npyData);
  }

  void loadSync({required String refPhNorm, required Uint8List npyBytes}) {
    if (_isLoaded) return;
    loadFromData(refPhNorm, ByteData.sublistView(npyBytes));
  }

  void loadFromData(String refPhNorm, ByteData npyData) {
    _refPhNorm = refPhNorm.trim();

    int offset = 0;
    const magic = [0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59]; // "\x93NUMPY"
    for (int i = 0; i < 6; i++) {
      if (npyData.getUint8(offset++) != magic[i]) {
        throw Exception('Invalid NPY file: bad magic number');
      }
    }

    final int majorVer = npyData.getUint8(offset++);
    offset++; // minorVer

    final int headerLen;
    if (majorVer == 1) {
      headerLen = npyData.getUint16(offset, Endian.little);
      offset += 2;
    } else if (majorVer == 2 || majorVer == 3) {
      headerLen = npyData.getUint32(offset, Endian.little);
      offset += 4;
    } else {
      throw Exception('Unsupported NPY version: $majorVer');
    }

    offset += headerLen;

    final int remainingBytes = npyData.lengthInBytes - offset;
    final int numElements = remainingBytes ~/ 2;
    final int byteOffset = npyData.offsetInBytes + offset;

    if (byteOffset % 2 != 0) {
      final Uint8List unaligned =
          npyData.buffer.asUint8List(byteOffset, remainingBytes);
      final Uint8List aligned = Uint8List.fromList(unaligned);
      _indexArray = aligned.buffer.asUint16List();
    } else {
      _indexArray = npyData.buffer.asUint16List(byteOffset, numElements);
    }

    final int numRows = _indexArray.length ~/ 7;
    if (numRows != _refPhNorm.length) {
      throw Exception(
        'Reference length (${_refPhNorm.length}) does not match index length ($numRows)',
      );
    }

    _isLoaded = true;
  }

  PhonemesSearchSpan _refIdxToSpan(int refIdx, {bool isEnd = false}) {
    if (refIdx < 0 || refIdx >= _refPhNorm.length) {
      throw RangeError('Reference index $refIdx out of range');
    }
    final int rowOffset = refIdx * 7;
    return PhonemesSearchSpan(
      surahIdx: _indexArray[rowOffset + 0],
      ayahIdx: _indexArray[rowOffset + 1],
      uthmaniWordIdx: _indexArray[rowOffset + 2],
      uthmaniCharIdx:
          isEnd ? _indexArray[rowOffset + 4] : _indexArray[rowOffset + 3],
      phonemesIdx:
          isEnd ? _indexArray[rowOffset + 6] : _indexArray[rowOffset + 5],
    );
  }

  Future<List<PhonemesSearchResult>> search(
    String query, {
    double errorRatio = 0.1,
  }) async {
    if (!_isLoaded) {
      throw Exception('PhoneticSearch must be loaded before searching');
    }

    final String normQuery = PhoneticSearch.normalizeQuery(query);
    if (normQuery.isEmpty) return const [];

    final int maxEdits = (normQuery.length * errorRatio).toInt();
    final List<FuzzyMatch> outs =
        findNearMatchesWebSafe(normQuery, _refPhNorm, maxEdits);
    if (outs.isEmpty) return const [];

    final List<PhonemesSearchResult> results = [];
    for (final out in outs) {
      final int startIdx = out.start.clamp(0, _refPhNorm.length - 1);
      final int endIdx = (out.end - 1).clamp(startIdx, _refPhNorm.length - 1);
      final int midIdx = ((startIdx + endIdx) ~/ 2).clamp(0, _refPhNorm.length - 1);
      results.add(
        PhonemesSearchResult(
          start: _refIdxToSpan(startIdx, isEnd: false),
          end: _refIdxToSpan(endIdx, isEnd: true),
          mid: _refIdxToSpan(midIdx, isEnd: false),
          distance: out.dist,
        ),
      );
    }

    results.sort((a, b) => a.distance.compareTo(b.distance));
    return results;
  }
}

/// Drop-in [VoiceSearchController] replacement that uses
/// [findNearMatchesWebSafe] on Web (`kIsWeb`) while preserving native background
/// Isolate execution on Android/iOS/Desktop.
class AppVoiceSearchController extends VoiceSearchController {
  final bool _forceWebSafeMode;
  WebSafePhoneticSearch? _webSearch;

  final StreamController<VoiceSearchResult> _webResultsController =
      StreamController<VoiceSearchResult>.broadcast();

  Future<void>? _webLoadFuture;
  bool _webIsSearching = false;
  String? _webQueuedText;
  String _lastRealtimeSearchedNorm = '';
  int _webSessionEpoch = 0;

  static const String _basmalahPh = 'بسملاهرحمانرحۦم';
  static const String _istiaadhaPh = 'ءعۥذبلاهمنشيطانرجۦم';

  AppVoiceSearchController({
    required super.engine,
    super.repository,
    @visibleForTesting WebSafePhoneticSearch? customSearch,
    @visibleForTesting bool forceWebSafeMode = false,
  })  : _webSearch = customSearch,
        _forceWebSafeMode = forceWebSafeMode;

  bool get _useWebSafeMode => kIsWeb || _forceWebSafeMode;

  @override
  Stream<VoiceSearchResult> get onSearchResult => _useWebSafeMode
      ? _webResultsController.stream
      : super.onSearchResult;

  @override
  Future<void> preloadIndex() {
    if (!_useWebSafeMode) return super.preloadIndex();
    if (_webSearch != null && _webSearch!.isLoaded) return Future.value();
    if (_webLoadFuture != null) return _webLoadFuture!;

    _webLoadFuture = () async {
      isIndexLoading.value = true;
      try {
        DebugLogger.logSimple(
          'VoiceSearch',
          'Loading Web-safe PhoneticSearch index...',
        );
        final search = _webSearch ?? WebSafePhoneticSearch();
        await search.load();
        _webSearch = search;
        DebugLogger.logSimple(
          'VoiceSearch',
          'Web-safe index loaded. Ready for search.',
        );
      } catch (e) {
        DebugLogger.logSimple(
          'VoiceSearch',
          'ERROR: Failed to load Web-safe phonetic search assets: $e',
        );
        _webSearch = null;
      } finally {
        isIndexLoading.value = false;
        _webLoadFuture = null;
      }
    }();
    return _webLoadFuture!;
  }

  @override
  void clear() {
    if (!_useWebSafeMode) {
      super.clear();
      return;
    }
    _webSessionEpoch++;
    currentResult.value = null;
    _webQueuedText = null;
    _lastRealtimeSearchedNorm = '';
    _webIsSearching = false;
  }

  @override
  Future<void> startSearch() async {
    if (!_useWebSafeMode) {
      await super.startSearch();
      return;
    }
    _webSessionEpoch++;
    clear();
    await preloadIndex();
    engine.resetBuffer();
  }

  static double _adaptiveErrorRatio(int qLen, {required double baseRatio}) {
    if (qLen < 16) return 0.15;
    if (qLen < 28) return 0.20;
    return baseRatio.clamp(0.20, 0.25);
  }

  @override
  Future<AnchorResult?> processRealtime(
    String partialText, {
    double errorRatio = 0.20,
    int minLength = 6,
    int maxCandidates = 8,
  }) async {
    if (!_useWebSafeMode) {
      return super.processRealtime(
        partialText,
        errorRatio: errorRatio,
        minLength: minLength,
        maxCandidates: maxCandidates,
      );
    }

    if (_webSearch == null || !_webSearch!.isLoaded) {
      await preloadIndex();
      if (_webSearch == null || !_webSearch!.isLoaded) return null;
    }

    final String normText = PhoneticSearch.normalizeQuery(partialText);
    if (normText.length < minLength) return null;

    if (_webIsSearching) {
      _webQueuedText = normText;
      return null;
    }

    if (normText == _lastRealtimeSearchedNorm) {
      return null;
    }

    _webIsSearching = true;
    final int epoch = _webSessionEpoch;
    AnchorResult? uniqueAnchor;

    try {
      String textToSearch = normText;

      while (true) {
        if (_webSessionEpoch != epoch) return null;
        _lastRealtimeSearchedNorm = textToSearch;

        // Yield cleanly on the Web UI thread so frame ticks and mic audio capture stay responsive.
        await Future<void>.delayed(Duration.zero);
        if (_webSessionEpoch != epoch) return null;

        final searchResult = await _executeWebSearch(
          textToSearch,
          errorRatio: errorRatio,
          maxCandidates: maxCandidates,
          allowHeavyProbes: false,
        );

        if (_webSessionEpoch != epoch) return null;

        if (searchResult != null) {
          _webResultsController.add(searchResult);
          currentResult.value = searchResult;

          if (searchResult.isUnique && searchResult.topMatch != null) {
            DebugLogger.log(
              'VoiceSearch',
              '⚡ [WEB] REALTIME UNIQUE MATCH: Surah ${searchResult.topMatch!.surah}, Ayah ${searchResult.topMatch!.ayah}',
            );
            uniqueAnchor = searchResult.toAnchorResult();
            break;
          }
        }

        if (_webQueuedText != null && _webQueuedText != textToSearch) {
          textToSearch = _webQueuedText!;
          _webQueuedText = null;
        } else {
          _webQueuedText = null;
          break;
        }
      }
    } finally {
      _webIsSearching = false;
    }

    return uniqueAnchor;
  }

  @override
  Future<AnchorResult?> stopSearch(
    String finalAsrText, {
    double errorRatio = 0.22,
    int maxCandidates = 8,
    bool requireUnique = false,
  }) async {
    if (!_useWebSafeMode) {
      return super.stopSearch(
        finalAsrText,
        errorRatio: errorRatio,
        maxCandidates: maxCandidates,
        requireUnique: requireUnique,
      );
    }

    if (_webSearch == null || !_webSearch!.isLoaded) {
      await preloadIndex();
      if (_webSearch == null || !_webSearch!.isLoaded) {
        DebugLogger.logSimple('VoiceSearch', 'Web search failed: index not loaded.');
        return null;
      }
    }

    final int epoch = _webSessionEpoch;
    final String normText = PhoneticSearch.normalizeQuery(finalAsrText);
    DebugLogger.log('VoiceSearch', '[WEB] Search input: "$normText"');

    if (normText.length < 4) {
      DebugLogger.log('VoiceSearch', '[WEB] Search aborted: input too short.');
      currentResult.value = null;
      return null;
    }

    final searchResult = await _executeWebSearch(
      normText,
      errorRatio: errorRatio,
      maxCandidates: maxCandidates,
      allowHeavyProbes: true,
    );

    if (_webSessionEpoch != epoch) return null;

    if (searchResult == null || searchResult.candidates.isEmpty) {
      DebugLogger.log('VoiceSearch', '[WEB] No match found.');
      currentResult.value = null;
      return null;
    }

    _webResultsController.add(searchResult);
    currentResult.value = searchResult;

    if (requireUnique && !searchResult.isUnique) {
      DebugLogger.log(
        'VoiceSearch',
        '[WEB] Result ambiguous (${searchResult.candidates.length} candidates); auto-anchor suppressed.',
      );
      return null;
    }

    final anchor = searchResult.toAnchorResult();
    DebugLogger.log(
      'VoiceSearch',
      '[WEB] Result: Surah ${anchor?.surah}, Ayah ${anchor?.ayah} (Candidates: ${searchResult.candidates.length}, isUnique: ${searchResult.isUnique})',
    );
    return anchor;
  }

  @override
  Future<VoiceSearchResult?> searchCandidates(
    String query, {
    double errorRatio = 0.22,
    int maxCandidates = 8,
    bool updateCurrentResult = false,
  }) async {
    if (!_useWebSafeMode) {
      return super.searchCandidates(
        query,
        errorRatio: errorRatio,
        maxCandidates: maxCandidates,
        updateCurrentResult: updateCurrentResult,
      );
    }

    await preloadIndex();
    if (_webSearch == null || !_webSearch!.isLoaded) return null;
    final result = await _executeWebSearch(
      query.trim(),
      errorRatio: errorRatio,
      maxCandidates: maxCandidates,
      allowHeavyProbes: true,
    );
    if (updateCurrentResult && result != null) {
      _webResultsController.add(result);
      currentResult.value = result;
    }
    return result;
  }

  Future<VoiceSearchResult?> _executeWebSearch(
    String text, {
    required double errorRatio,
    required int maxCandidates,
    required bool allowHeavyProbes,
  }) async {
    final String normText = PhoneticSearch.normalizeQuery(text);
    final int qLen = normText.length;
    if (qLen < 4) return null;

    String textToSearch = normText;
    if (textToSearch.length > 18) {
      final istMatches = findNearMatchesWebSafe(_istiaadhaPh, textToSearch, 4);
      if (istMatches.isNotEmpty && istMatches.first.start <= 3) {
        final suf = textToSearch.substring(istMatches.first.end).trim();
        if (suf.length >= 6) {
          textToSearch = suf;
        }
      }
    }
    if (textToSearch.length > 18) {
      final basMatches = findNearMatchesWebSafe(_basmalahPh, textToSearch, 3);
      if (basMatches.isNotEmpty && basMatches.first.start <= 3) {
        final suf = textToSearch.substring(basMatches.first.end).trim();
        if (suf.length >= 6) {
          textToSearch = suf;
        }
      }
    }

    final int searchLen = textToSearch.length;
    final double effectiveRatio =
        _adaptiveErrorRatio(searchLen, baseRatio: errorRatio);

    List<PhonemesSearchResult> rawMatches =
        await _webSearch!.search(textToSearch, errorRatio: effectiveRatio);

    if (rawMatches.isEmpty && textToSearch != normText) {
      rawMatches =
          await _webSearch!.search(normText, errorRatio: effectiveRatio);
    }

    if (rawMatches.isEmpty && allowHeavyProbes && searchLen >= 12) {
      final List<int> probeCuts = [
        (searchLen * 0.25).toInt(),
        (searchLen * 0.45).toInt(),
        (searchLen * 0.65).toInt(),
      ];
      for (final cut in probeCuts) {
        final suffix = textToSearch.substring(cut).trim();
        if (suffix.length >= 8) {
          await Future<void>.delayed(Duration.zero);
          final double sufRatio =
              _adaptiveErrorRatio(suffix.length, baseRatio: errorRatio);
          final suffixMatches =
              await _webSearch!.search(suffix, errorRatio: sufRatio);
          if (suffixMatches.isNotEmpty) {
            rawMatches = suffixMatches;
            break;
          }
        }
      }
    }

    // If both opening hesitation and trailing noise remain on a long phrase,
    // check leading/core prefixes when finishing search.
    if (rawMatches.isEmpty && allowHeavyProbes && searchLen >= 22) {
      final int prefixLen = (searchLen * 0.72).toInt();
      if (prefixLen >= 12) {
        await Future<void>.delayed(Duration.zero);
        final prefix = textToSearch.substring(0, prefixLen).trim();
        final double preRatio =
            _adaptiveErrorRatio(prefix.length, baseRatio: errorRatio);
        rawMatches = await _webSearch!.search(prefix, errorRatio: preRatio);
      }
    }

    if (rawMatches.isEmpty) return null;

    final Map<String, PhonemesSearchResult> bestPerAyah = {};
    for (final r in rawMatches) {
      final key = '${r.mid.surahIdx}:${r.mid.ayahIdx}';
      final existing = bestPerAyah[key];
      if (existing == null || r.distance < existing.distance) {
        bestPerAyah[key] = r;
      }
    }

    final sorted = bestPerAyah.values.toList()
      ..sort((a, b) => a.distance.compareTo(b.distance));

    final List<AyahSearchMatch> candidates = [];
    for (final r in sorted.take(maxCandidates)) {
      final int s = r.mid.surahIdx;
      final int a = r.mid.ayahIdx;
      final QuranVerse? verse = repository?.getVerse(s, a);

      final double score =
          (1.0 - (r.distance / math.max(1, searchLen))).clamp(0.0, 1.0);

      int startAyah = r.start.ayahIdx;
      int endAyah = r.end.ayahIdx;
      if (r.start.surahIdx != r.end.surahIdx) {
        if (s == r.start.surahIdx) {
          endAyah = r.mid.ayahIdx;
        } else {
          startAyah = 1;
        }
      }

      candidates.add(
        AyahSearchMatch(
          surah: s,
          ayah: a,
          startAyah: startAyah,
          endAyah: endAyah,
          score: score,
          distance: r.distance,
          uthmaniWordIdx: r.mid.uthmaniWordIdx,
          startWordIdx: r.start.uthmaniWordIdx,
          endWordIdx: r.end.uthmaniWordIdx,
          surahNameAr: verse?.surahName,
          surahNameEn: verse?.surahNameEn,
          textUthmani: verse?.textUthmani,
        ),
      );
    }

    if (candidates.isEmpty) return null;

    bool isUnique = false;
    if (candidates.length == 1) {
      final int d0 = candidates[0].distance;
      if (d0 <= 1 || (d0 / math.max(1, searchLen)) <= 0.12) {
        isUnique = true;
      }
    } else if (candidates.length > 1) {
      final int d0 = candidates[0].distance;
      final int d1 = candidates[1].distance;
      final int gap = d1 - d0;

      if (d0 == 0) {
        final int minGap = (searchLen >= 18) ? 2 : 3;
        isUnique = gap >= minGap;
      } else if (d0 <= 1 && searchLen >= 18) {
        isUnique = gap >= 3;
      }
    }

    if (isUnique &&
        candidates.length > 1 &&
        candidates[0].surah == 1 &&
        candidates[0].ayah == 1) {
      isUnique = false;
    }

    if (isUnique &&
        candidates.first.surah == 16 &&
        candidates.first.ayah == 98 &&
        qLen <= 25) {
      isUnique = false;
    }

    return VoiceSearchResult(
      queryText: text,
      candidates: candidates,
      isUnique: isUnique,
      topMatch: candidates.first,
    );
  }

  @override
  void dispose() {
    _webResultsController.close();
    super.dispose();
  }
}
