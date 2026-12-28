# Dokki

Escáner Android sin cuentas, anuncios ni marcas de agua. Probado con Flutter 3.44.4, JDK 17 o superior, Android SDK 35 y Android NDK 28.2.13676358.

```sh
flutter doctor
flutter doctor --android-licenses
flutter pub get
flutter devices
flutter run -d <id-del-dispositivo>
```

El escáner ML Kit puede requerir la descarga inicial de componentes de Google Play Services; después los escaneos se guardan en el almacenamiento privado de la app. Los documentos se comparten mediante el diálogo nativo Android. Desinstalar la app elimina los archivos guardados. No se requiere permiso de almacenamiento porque se usa almacenamiento privado y el proveedor de archivos de `share_plus`.
