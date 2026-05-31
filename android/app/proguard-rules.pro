# standalone Unity Activity가 flutter_unity_widget_2의 UnityPlayerUtils를
# JNI/reflection으로 호출하므로 R8/dex shrinker가 제거하지 않도록 강제 keep.
-keep class com.xraph.plugin.flutter_unity_widget.** { *; }
-keep class com.unity3d.player.** { *; }

# Unity native interface
-keepattributes JavascriptInterface
-keep class * extends java.lang.annotation.Annotation { *; }
