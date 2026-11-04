# CamiloEdit (antes SHELBY PHOTO EDIT)

Editor de textos en capturas de pantalla para iPhone. Detecta los textos con Apple Vision,
borra el texto elegido reconstruyendo el fondo con los píxeles vecinos y escribe el nuevo
imitando la fuente, el grosor, el tamaño, el color y el espaciado del original.
Todo se procesa en el teléfono: no usa internet ni servicios externos.

## Qué hace (implementado)

| Función | Cómo |
|---|---|
| Importar desde Fotos o Archivos | `PhotosPicker` con `preferredItemEncoding: .current` (sin recomprimir) y `fileImporter`. Resolución original; si la foto viene rotada se endereza con Core Image. |
| Detección de textos | `VNRecognizeTextRequest` en modo preciso, sin "corrección" de idioma para no alterar números. Cajas por palabra o por línea, con coordenadas en píxeles. |
| Selección táctil y zoom | Lienzo `UIScrollView`: pellizcar o tocar dos veces para hacer zoom hasta ver píxeles; tocar un recuadro lo selecciona. |
| Análisis de estilo | Separa letras y fondo (umbral Otsu + componentes conectados a la caja detectada): color del texto, color del fondo y caja exacta de la tinta. |
| Fuente, grosor, tamaño y espaciado | Prueba 9 familias de iOS × sus grosores, calcula el tamaño por la altura de la tinta y el espaciado por el ancho, dibuja cada candidata sobre el original y elige la de forma más parecida. Un texto fino no se reemplaza por uno grueso. |
| Borrado del texto | Solo los píxeles de las letras (más su borde suavizado). Relleno de afuera hacia adentro y relajación armónica: continúa colores planos y degradados sin manchas ni rectángulos. Los íconos y líneas cercanos no se tocan. |
| Texto nuevo | Misma línea base y alineación (izquierda, centro o derecha). Si no cabe, se reduce hasta el siguiente texto de la línea o el borde. |
| Ajustes manuales | Tamaño, grosor, familia, espaciado, color, opacidad y alineación, con vista previa en vivo. |
| Deshacer y rehacer | Historial de 20 pasos. |
| Exportar | PNG (sin pérdida) o JPEG con las mismas dimensiones; se guarda en Fotos. |
| Marca EDITADA | Las imágenes normales se guardan sin marca visible (solo un aviso en los metadatos). Si la captura parece un comprobante o documento (pago, saldo, transferencia y montos), lleva la franja "EDITADA · CamiloEdit" y una etiqueta "EDITADO" en cada zona cambiada. |

Fuera de las zonas editadas (y de la marca, en comprobantes), los píxeles exportados en PNG son idénticos
al original (lo comprueban las pruebas).

### Limitaciones conocidas

- La fuente solo se elige entre las que trae iOS (SF Pro, SF Pro Rounded, SF Mono, New York,
  Helvetica Neue, Avenir Next, Arial, Georgia y Courier New). Las capturas de iPhone usan SF Pro,
  así que coinciden. Si la app de origen usa otra fuente, se elige la más parecida y se ajusta a mano.
- La reconstrucción del fondo es muy buena en fondos planos o degradados (casi todas las interfaces).
  Sobre fotos o texturas el borrado queda suavizado.
- Si Vision lee mal un texto (por ejemplo, letras muy pequeñas), el análisis de la fuente pierde precisión.
- No hay selección manual con PencilKit (era opcional): por ahora solo se editan los textos detectados.

## Estructura

```
App/                       Interfaz SwiftUI (iOS 16+)
  ContentView.swift        Pantalla principal, importar, exportar, deshacer y rehacer
  EditPanel.swift          Panel inferior de edición
  ZoomableCanvas.swift     Lienzo con zoom y recuadros (UIKit)
  EditorViewModel.swift    Estado, historial y guardado en Fotos
Packages/ShelbyCore/       Motor (Swift Package, se prueba en macOS sin simulador)
  TextRecognizer.swift     Vision
  GlyphSegmenter.swift     Separar letras y fondo
  FontMatcher.swift        Detectar fuente, grosor, tamaño y espaciado
  Inpainter.swift          Reconstruir el fondo
  TextRenderer.swift       Dibujar con Core Text y ubicar el texto
  EditorEngine.swift       Une todo
  Provenance.swift         Marca EDITADA
  ImageIOHelpers.swift     Abrir y exportar PNG/JPEG
  EditHistory.swift        Deshacer y rehacer
  Tests/                   Pruebas unitarias
project.yml                Proyecto Xcode (se genera con XcodeGen)
.github/workflows/build.yml  Compila y prueba en un Mac en la nube
```

## Cómo se compila (sin Mac)

Apple solo permite compilar apps de iPhone en macOS. Este PC es Windows, por eso la
compilación ocurre en GitHub Actions (un Mac en la nube, gratis):

1. Cada `git push` a `main` corre las pruebas (`swift test`) y compila la app sin firmar.
2. El resultado queda en la rama `ci` del repositorio: `status.txt`, `test.log`, `build.log`
   y, si compiló, `ShelbyPhotoEdit.ipa`.

Con un Mac también se puede: `brew install xcodegen && xcodegen generate`, abrir
`ShelbyPhotoEdit.xcodeproj`, elegir tu equipo en *Signing & Capabilities* y pulsar Ejecutar.

## Cómo instalarla en el iPhone desde Windows (gratis)

Se usa **Sideloadly**, que firma la app con tu Apple ID gratuito.

1. Instala **iTunes desde la web de Apple** (no la versión de la Microsoft Store):
   https://www.apple.com/itunes/download/win64 . Sideloadly la necesita para ver el iPhone.
2. Descarga e instala **Sideloadly** desde https://sideloadly.io .
3. Conecta el iPhone por cable, desbloquéalo y toca **Confiar en este computador**.
4. Abre Sideloadly:
   - En *IPA* arrastra `ShelbyPhotoEdit.ipa`.
   - En *Apple ID* escribe tu correo de Apple (mejor uno secundario).
   - Pulsa **Start** y escribe la contraseña de ese Apple ID cuando la pida.
5. En el iPhone: **Ajustes > General > VPN y gestión de dispositivos**, toca tu correo y **Confiar**.
6. En iOS 16 o más nuevo: **Ajustes > Privacidad y seguridad > Modo de desarrollador**, actívalo
   y reinicia cuando lo pida.
7. Abre **CamiloEdit**.

Con un Apple ID gratuito la app deja de abrir a los **7 días**. Para renovarla, conecta el
iPhone y repite el paso 4 (no se pierde nada).
