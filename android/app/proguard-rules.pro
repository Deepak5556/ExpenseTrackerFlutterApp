# Keep Room database implementations (WorkManager's WorkDatabase_Impl) instantiated via reflection.
-keep class * extends androidx.room.RoomDatabase {
    public <init>();
    <init>(...);
    *;
}
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.** { *; }
-keep class * extends androidx.startup.Initializer {
    public <init>();
}

# Keep notification models used via Gson reflection by flutter_local_notifications.
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }

# Keep Google Play Services / Credential Manager / AdMob entry points & annotations.
-keepattributes *Annotation*
-keep class com.app.tracker.expense_journal_budget.** { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}
