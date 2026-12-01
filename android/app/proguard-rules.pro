# ===== Room：保留实体、DAO 及 Room 生成的实现类 =====
-keep class life.lifememory.echosoftime.data.** { *; }
-keep @androidx.room.Entity class * { *; }
-keep @androidx.room.Dao interface * { *; }
-keep class * extends androidx.room.RoomDatabase { *; }

# ===== kotlinx.serialization：保留可序列化 DTO 及其 $serializer =====
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class **$$serializer { *; }
-keepclasseswithmembers class life.lifememory.echosoftime.data.** {
    kotlinx.serialization.KSerializer serializer(...);
}

# ===== Google Play Billing =====
-keep class com.android.billingclient.** { *; }
-dontwarn com.android.billingclient.**

# ===== 数据类字段名（序列化/反射依赖） =====
-keepclassmembers class life.lifememory.echosoftime.data.** {
    <fields>;
}
