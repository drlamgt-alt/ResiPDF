# ResiPDF en TestFlight y en el App Store (para venderla)

Primero TestFlight, para que la instales y la pruebes en tu iPad. Cuando funcione bien, la misma versión se envía a revisión y se publica de pago en el App Store.

Lo técnico ya está listo en el proyecto:
- El workflow **TestFlight** de GitHub compila, firma y sube la app.
- El manifiesto de privacidad que exige Apple.
- La declaración de cifrado: la app no usa cifrado propio.
- El icono de 1024 px, sin transparencia.
- La política de privacidad ([PRIVACIDAD.md](PRIVACIDAD.md)).

Te faltan los pasos que solo puedes hacer tú: identidad, pago y contratos con Apple.

---

## Parte 1 · TestFlight

### 1. Inscríbete en Apple Developer (99 USD/año)
1. Entra a **developer.apple.com/programs/enroll** con tu Apple ID. Necesitas la verificación en dos pasos activada.
2. Elige **Individual / Persona física**.
   - En la tienda aparecerá **tu nombre** como vendedor.
   - Si quieres que salga una empresa, necesitas un número D-U-N-S y tarda más.
3. Paga. La aprobación suele llegar por correo en 1–2 días.

### 2. Crea la app en App Store Connect
1. Entra a **appstoreconnect.apple.com** y ve a **Apps → ＋ → Nueva app**.
2. Llena los campos:
   - **Plataforma:** iOS.
   - **Nombre:** `ResiPDF`. Si ya está ocupado, prueba `ResiPDF – Cirugía` o similar.
   - **Idioma principal:** Español (México), o el de tu país.
   - **Bundle ID:** pulsa «Registrar un nuevo bundle ID» en developer.apple.com → Identifiers.
     - Recomendado: `com.resipdf.app`, que es el que ya usa el proyecto.
     - Si Apple te dice que está ocupado, usa otro, por ejemplo `com.tuapellido.resipdf`, y anótalo.
   - **SKU:** `resipdf`.
   - **Acceso:** acceso completo.

### 3. Crea la clave para que GitHub suba la app
1. En App Store Connect ve a **Usuarios y acceso → Integraciones → Claves de API de App Store Connect** y pulsa **＋**.
2. Nombre: `GitHub`. Acceso: **Admin**. Es necesario para que GitHub cree los certificados solo.
3. Apunta el **Issuer ID** (arriba) y el **Key ID**.
4. Descarga el archivo **AuthKey_XXXX.p8**. Solo se puede descargar **una vez**; guárdalo bien.
5. Tu **Team ID** está en developer.apple.com → **Account → Membership details**. Son 10 caracteres.

### 4. Pon esos datos en GitHub
Entra a **github.com/drlamgt-alt/ResiPDF → Settings → Secrets and variables → Actions**.

| Pestaña | Nombre | Valor |
|---|---|---|
| Variables | `BUNDLE_ID` | el Bundle ID del paso 2 (ej. `com.resipdf.app`) |
| Variables | `TEAM_ID` | tu Team ID (10 caracteres) |
| Secrets | `ASC_KEY_ID` | Key ID |
| Secrets | `ASC_ISSUER_ID` | Issuer ID |
| Secrets | `ASC_KEY_P8` | abre el `.p8` con el Bloc de notas y pega **todo** el texto, incluidas las líneas `BEGIN` y `END` |

> Nunca pegues la clave `.p8` en un chat ni en un archivo del repositorio: va solo en *Secrets*.

### 5. Compila y sube
1. En GitHub ve a **Actions → TestFlight → Run workflow**.
2. Espera unos 10–15 minutos. Si sale en verde, la versión aparece en App Store Connect → **TestFlight**.
3. La primera vez Apple tarda unos minutos más en «procesar» la compilación.

### 6. Instálala en tu iPad
1. En App Store Connect ve a **TestFlight → Pruebas internas → ＋** y crea un grupo, por ejemplo «Yo».
2. Añade tu correo de Apple.
3. En el iPad, instala **TestFlight** desde el App Store.
4. Abre el correo de invitación y toca **Instalar**.

Cada vez que corras el workflow, la versión nueva te llega a TestFlight. Cada compilación dura 90 días.

---

## Parte 2 · Venderla en el App Store

### 7. Contratos, impuestos y banco (obligatorio para cobrar)
1. En App Store Connect ve a **Negocios / Acuerdos, impuestos y banca**.
2. Acepta el **Acuerdo de apps de pago** (*Paid Apps Agreement*).
3. Añade tu **cuenta bancaria**, donde Apple te deposita.
4. Llena los **formularios de impuestos**. Fuera de EE. UU. es el **W-8BEN**, y Apple lo guía paso a paso.
5. Hasta que el acuerdo diga **Activo**, la app solo puede ser gratis.

### 8. Precio
1. Ve a **App → Precios y disponibilidad**.
2. Elige el precio, por ejemplo 4.99 o 9.99 USD, y los países.
3. Apple se queda con el **15 %** si te inscribes en el *App Store Small Business Program*; si no, con el 30 %.
   - **Inscríbete** en el programa: es gratis y se pide en developer.apple.com.

### 9. Ficha de la tienda
Copia y pega estos textos. Puedes cambiarlos.

**Nombre** (30 caracteres máx.): `ResiPDF`

**Subtítulo** (30 máx.): `Subraya y estudia tus libros`

**Texto promocional** (170 máx.):
> 7 colores con significado, doble toque del Pencil para subrayar, cuadernos tipo libreta y una guía de estudio que se arma sola con tus marcas.

**Descripción**:
> ResiPDF es el lector de PDF para estudiar en serio con Apple Pencil, pensado para residentes y estudiantes de medicina.
>
> SUBRAYA RÁPIDO
> • 7 colores con un significado claro: idea principal, pregunta de examen, memorizar exacto, conducta y tratamiento, definición, alerta clínica y «no lo entendí».
> • Doble toque del Pencil para cambiar entre resaltar y subrayar.
> • Rueda de colores con un dedo y paleta para la mano izquierda.
> • El resaltado se ajusta solo a las palabras, aunque el trazo salga torcido.
> • Tapas de autoevaluación para ocultar cifras, dosis o pasos quirúrgicos.
>
> ESTUDIA MEJOR
> • Guía de estudio automática: tus marcas organizadas por tema, con preguntas y repaso.
> • Anexos que se llenan solos: preguntas, para memorizar, figuras, dudas e ideas.
> • Cuadernos por libro con hojas Cornell, caso clínico, preguntas y respuestas, rayado, cuadrícula y más.
> • Recorta figuras del libro y pégalas en tu cuaderno.
>
> TU INFORMACIÓN ES TUYA
> • Las marcas se guardan en el mismo PDF y se ven en cualquier lector.
> • Sincroniza tus cuadernos entre iPads con tu propio iCloud Drive.
> • Exporta a PDF, imágenes, Markdown, Anki o texto.
> • Sin cuentas, sin publicidad y sin rastreo.
>
> Modo noche y sepia para estudiar de madrugada.

**Palabras clave** (100 máx., separadas por coma, sin espacios):
`pdf,subrayar,resaltar,medicina,cirugia,residente,estudio,anotar,pencil,cuaderno,anki,examen,enarm`

**Categoría principal:** Educación. **Secundaria:** Medicina.

**URL de política de privacidad:**
`https://github.com/drlamgt-alt/ResiPDF/blob/main/PRIVACIDAD.md`

**URL de soporte:** `https://github.com/drlamgt-alt/ResiPDF/issues`

**Copyright:** `2026 Tu nombre`

### 10. Privacidad de la app (las «etiquetas»)
En **App → Privacidad de la app** responde: **«No, no recopilamos datos de esta app»**.

### 11. Clasificación por edad
Responde «No» a todo. Sale **4+**.

### 12. Capturas de pantalla
- Apple pide capturas de **iPad de 13 pulgadas** (2064 × 2752 o 2048 × 2732).
- El workflow **Capturas** ya las genera con el simulador de iPad Pro 13″. Las encuentras en Releases → **capturas**.
- Sube de 3 a 10. Las mejores para la tienda:
  - Leyenda de 7 colores.
  - Libro subrayado.
  - Guía de estudio.
  - Cuaderno junto al libro.
  - Mis cuadernos.
  - Modo noche.

### 13. Información para la revisión
- **Notas para el revisor**: «La app no requiere cuenta. Para probarla, abra cualquier PDF desde Archivos y marque con el Apple Pencil (o con el dedo desde la paleta). Los cuadernos se abren con el botón Cuadernos.»
- **Datos de contacto**: tu nombre, teléfono y correo. Solo los ve Apple.

### 14. Enviar a revisión
1. Ve a **App → Distribución → versión 1.0**.
2. En **Compilación**, elige la que ya probaste en TestFlight.
3. Pulsa **Añadir para revisión → Enviar**.

La revisión suele tardar 1–3 días. Si Apple pide cambios, pásame su mensaje y lo corrijo.

---

## Qué hago yo y qué haces tú

| Tú | Yo |
|---|---|
| Inscripción y pago a Apple | Que compile, firme y suba solo |
| Crear la app y la clave en App Store Connect | Corregir cualquier error del workflow |
| Contratos, impuestos y banco | Capturas, textos de la ficha y política |
| Precio y botón «Enviar a revisión» | Cambios que pida Apple en la revisión |
