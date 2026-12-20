# Retrofit 2.11 supplies its interface, generic return type and annotation rules.
# Gson reflects on these six auth wire types and the nested signup metadata.
# Unannotated fields must retain JSON names. Class names can still be shortened.
-keep,allowoptimization,allowobfuscation class com.fitcommit.app.services.dto.* {
    <init>();
}
-keepclassmembers,allowoptimization class com.fitcommit.app.services.dto.* {
    !static !transient <fields>;
}

# ARCore ships its own JNI rules. MediaPipe tasks-core 1.1.1 uses these
# names from libmediapipe_tasks_jni in addition to Java native declarations.
-keep class com.google.mediapipe.framework.MediaPipeException {
    <init>(int,byte[]);
    <init>(int,java.lang.String);
}
-keep class com.google.mediapipe.framework.Packet {
    public static *** create(long);
    public long getNativeHandle();
    public void release();
}
-keep interface com.google.mediapipe.framework.PacketCallback { void process(...); }
-keep interface com.google.mediapipe.framework.PacketListCallback { void process(...); }
-keep interface com.google.mediapipe.framework.TextureReleaseCallback { void release(...); }
-keep class com.google.mediapipe.framework.ProtoUtil$SerializedMessage {
    <init>();
    java.lang.String typeName;
    byte[] value;
}
-keepnames class com.google.mediapipe.framework.PacketCreator

# MediaPipe's protobuf-lite runtime resolves the instance fields named in
# generated message schemas by reflection. Keep only these fields on live
# messages. Classes, methods, static fields and unused messages can shrink.
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite {
    !static <fields>;
}

# Repeated protobuf elements may only be referenced by a class literal.
# Keep their no-arg constructor so R8 cannot make a live message abstract.
-keepclassmembers,allowobfuscation class com.google.mediapipe.** extends com.google.protobuf.GeneratedMessageLite {
    <init>();
}
