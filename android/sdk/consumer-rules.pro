# JNA resolves native callbacks and structure fields through reflection.
-keep class com.papo.sdk.generated.** { *; }
# The one final native image calls these exact JVM symbols through JNI.
-keep class com.papo.sdk.NativeVideo { native <methods>; }
# Native code opens the call camera through these methods by name, and it calls back natively.
-keep class com.papo.sdk.CallCamera {
    public int[] open(long, boolean);
    public boolean start(long);
    public void stop(long);
    public void close(long, boolean);
    native <methods>;
}
# Native code tells the shared screen's host it was let go of through this method, by name.
-keep class com.papo.sdk.CallScreenCapture {
    private void released();
    native <methods>;
}
# The native surface writer tells each new picture size through this method, by name.
-keep class com.papo.sdk.PictureSizeSink { void shown(int, int); }
# JNA's own classes are reached by reflection and ship no R8 rules.
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
# JNA's AWT helper references desktop-only AWT classes absent on Android.
-dontwarn java.awt.**
