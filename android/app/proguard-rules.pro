# Preserve flutter_local_notifications scheduled alarm models and receivers in release R8 builds.
-keep class com.dexterous.** { *; }
-keepclassmembers class com.dexterous.** { *; }
-keep enum com.dexterous.** { *; }

# Preserve Gson deserialization metadata for NotificationDetails JSON extras.
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep class com.google.gson.** { *; }
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

# Preserve Flutter engine, Play Core, Google Sign-In & AndroidX AppWidget classes under R8.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn com.google.android.play.core.**
-keep class com.google.android.gms.** { *; }
-keep class com.google.api.** { *; }
-keep class com.htodoai.h_todo_ai.** { *; }

