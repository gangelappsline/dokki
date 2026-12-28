# Dokki

Escáner Android sin cuentas, anuncios ni marcas de agua. Requiere Flutter 3.22+ y Android SDK 35.

```sh
flutter create --platforms android .  # genera el wrapper Gradle si no existe
flutter pub get
flutter run
```

El escáner ML Kit puede requerir la descarga inicial de componentes de Google Play Services; después los escaneos se guardan en el almacenamiento privado de la app. Los documentos se comparten mediante el diálogo nativo Android. Desinstalar la app elimina los archivos guardados. No se requiere permiso de almacenamiento porque se usa almacenamiento privado y el proveedor de archivos de `share_plus`.
