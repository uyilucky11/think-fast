# R8 rules for release builds (on top of Flutter's and each library's own).

# Room databases are created by reflection through their generated no-arg
# constructor (e.g. androidx.work.impl.WorkDatabase_Impl, used by WorkManager,
# which Google Mobile Ads pulls in). The rule shipped with room-runtime 2.2.5
# keeps the classes but not their constructors, and current R8 no longer keeps
# the default constructor implicitly, so the app crashed at launch with
# "Failed to create an instance of androidx.work.impl.WorkDatabase".
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
