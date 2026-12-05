# Keep Android manifest entry points, widgets, services, and providers.
-keep public class app.asechka.android.MainActivity { *; }
-keep public class app.asechka.android.DisposableCameraActivity { *; }
-keep public class app.asechka.android.TimeVaultActivity { *; }
-keep public class app.asechka.android.LiveLocationService { *; }
-keep public class app.asechka.android.SyncJob { *; }
-keep public class app.asechka.android.UpdateProvider { *; }
-keep public class app.asechka.android.UniverseWidgets { *; }
-keep public class app.asechka.android.UniverseWidgets$* { *; }

# Keep inner attributes and stack trace readability.
-keepattributes SourceFile,LineNumberTable,InnerClasses,EnclosingMethod,Signature
-renamesourcefileattribute SourceFile

# Keep standard org.json and reflection-safe enums.
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}
-dontwarn org.json.**
