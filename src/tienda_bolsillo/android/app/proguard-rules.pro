# Agora SDK invoca métodos Java por nombre desde código nativo (JNI) --
# sin este keep, R8 puede renombrar/eliminar esas clases y la llamada 1 a 1
# falla en release aunque funcione perfecto en debug.
-keep class io.agora.** { *; }
-dontwarn io.agora.**

# Firebase Messaging / Cloud Messaging usan reflection para deserializar
# mensajes y resolver el ícono/canal de notificación.
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# flutter_local_notifications: el receiver que despierta la app al tocar
# una notificación se resuelve por nombre de clase.
-keep class com.dexterous.** { *; }
