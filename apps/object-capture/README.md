# Escáner 3D

App de iPhone que escanea **objetos** con cámara y LiDAR (Object Capture de Apple). Es independiente de `house-capture`, que escanea ambientes.

- **Equipo:** iPhone o iPad con LiDAR, chip A14 o superior, iOS 17 o superior.
- **En el teléfono:** captura guiada, modelo USDZ de calidad reducida (hasta 50 mil triángulos: es el límite de iOS), medidas y STL en milímetros con corrección por calibre.
- **Máxima precisión:** compartir el ZIP de fotos y correr `mac/reconstruir.swift` en una Mac (hasta 30 millones de triángulos).
- **Compilar sin Mac:** workflow manual «Escaner 3D de objetos (ipa sin firmar)».

La escala sale del sensor y puede tener error. Para una pieza que encastra, medí una cota con calibre y cargala en la app antes de sacar el STL.
