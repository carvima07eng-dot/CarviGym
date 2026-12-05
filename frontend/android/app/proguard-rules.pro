# Keep ML Kit & Firebase ComponentRegistrars instantiated via reflection by MlKitInitProvider at startup
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    public <init>();
    public java.util.List getComponents();
}
-keep class com.google.firebase.components.ComponentRegistrar { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google_mlkit_** { *; }
-keep class com.google.research.xeno.** { *; }

# Keep AndroidX Startup Initializers & WorkManager
-keep class * implements androidx.startup.Initializer {
    public <init>();
}
-keep class androidx.work.** { *; }

# Keep CameraX providers & Flutter CameraX plugin
-keep class androidx.camera.** { *; }
-keep class io.flutter.plugins.camerax.** { *; }

# Keep FlutterSecureStorage ciphers & enums (uses Enum.valueOf at startup)
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep enum com.it_nomads.fluttersecurestorage.** { *; }

# Keep FlutterTts, SpeechToText & JNI plugins
-keep class com.eyedeadevelopment.fluttertts.** { *; }
-keep class com.csdcorp.speech_to_text.** { *; }
-keep class com.github.dart_lang.jni.** { *; }
-keep class com.github.dart_lang.jni_flutter.** { *; }

# Strip verbose/debug/info logs from release builds so diagnostics never leak runtime metadata
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
