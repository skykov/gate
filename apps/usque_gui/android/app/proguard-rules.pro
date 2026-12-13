# JNI entry points are resolved by exact Java class and method names, so the
# package, the object name and every `native` method have to survive shrinking.
-keep class xyz.gate.vpn.NativeEngine {
    *;
}
-keepclasseswithmembernames class * {
    native <methods>;
}

# Android instantiates these components from the manifest. Keep the service's
# @Keep callbacks as their names are also resolved by Rust through JNI.
-keep class xyz.gate.vpn.MainActivity { *; }
-keep class xyz.gate.vpn.GateVpnService { *; }
-keep @androidx.annotation.Keep class * { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep <methods>;
}
