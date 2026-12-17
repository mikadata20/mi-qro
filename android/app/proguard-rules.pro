# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }

# Keep Android entry points (Activity, Services, BroadcastReceivers)
-keep class com.ngabar.app.MainActivity { *; }
-keep class com.ngabar.app.ScreenRecordService { *; }

# Ignore Flutter's optional Play Core references
-dontwarn com.google.android.play.core.**
-dontwarn javax.annotation.**
-dontwarn org.slf4j.**

# CRITICAL: Keep Sherpa-ONNX C++ JNI bindings safe from R8 removal
-keep class com.k2fsa.sherpa.** { *; }

# Flutter WebRTC JNI bindings
-keep class com.cloudwebrtc.webrtc.** { *; }
-keep class org.webrtc.** { *; }
-keep class org.jni_zero.** { *; }
-dontwarn org.jni_zero.JniZeroJni

# Google Play Billing & MLKit (mobile_scanner)
-keep class com.android.vending.billing.** { *; }
-keep class com.android.billingclient.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**
