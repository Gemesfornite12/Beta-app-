# OmniStudio Beta — auditoría y hoja de ruta

Fecha de revisión: 2026-11-18 (actualización de módulos)  
Repositorio: `Gemesfornite12/OmniStudio-Flutter-Prototype`  
Rama auditada: `ci/codemagic-ios-cloud-build-staging-2026-11-13`  
Rama de trabajo: `fix/sara-staging-release-supabase-isolation`

## Alcance y reglas de seguridad

Esta rama es una rama de trabajo; su nombre no determina el entorno al que se conecta la aplicación. La selección de producción o pruebas depende de la configuración de compilación y de los endpoints utilizados por cada módulo.

- No cambiar la URL ni el proyecto Supabase actualmente configurado en la aplicación.
- No cambiar reglas, buckets, funciones, datos ni credenciales de producción.
- No incluir claves service-role, secretos de Firebase ni claves privadas en Flutter.
- No eliminar ni sustituir funciones existentes sin compatibilidad comprobada.
- Mantener Android e iOS en la misma base Flutter.
- Los builds de validación deben ser Release.
- No publicar en tiendas ni fusionar a la rama principal sin autorización explícita.
- Antes de implementar escrituras nuevas, documentar el esquema y las reglas existentes de Firebase/Supabase y validar autorización por UID.

## Inventario comprobado

| Área | Código encontrado | Estado |
|---|---|---|
| Autenticación | `lib/auth/auth_gateway.dart`, Firebase Auth | Parcial: inicio/cierre de sesión y Google/correo; falta validar flujos completos de cuenta y perfil. |
| Chat | `lib/chat/` | Parcial: canales, mensajes en tiempo real, texto, imágenes, videos, GIF por selector y entrada compatible con teclado Android; reacciones básicas y búsqueda local de mensajes. Pendientes: notas de voz, estados de entrega/lectura reales, typing/presence, llamadas y administración de canales/grupos. |
| Social | `lib/social/` | Parcial: feed, publicaciones de texto, Me gusta y búsqueda local por autor/texto/tema. El modelo contempla medios, pero faltan cargas y reproducción privadas, comentarios, perfiles/seguimiento/visibilidad e historias. |
| Cámara/filtros | `packages/mediapipe_face_tracker/` y `CameraFilterScreen` | Existe seguimiento local de rostro y captura; la vista previa documenta que la foto es temporal y no se sube. |
| Mapas | `lib/maps/omnistudio_maps_screen.dart` | Implementación presente con Mapbox, geocodificación, rutas y GPS; falta validar token y pruebas físicas. |
| Sara IA | `lib/sara/` | Pantallas existentes de chat, navegador, análisis de imagen/video, tareas y credenciales. Deben verificarse los endpoints efectivos y los contratos del Worker antes de unificar. |
| Notificaciones | `lib/notifications/omni_push_notifications.dart` | Integración FCM/local presente; falta comprobar permisos, registro de tokens, APNs y entrega real en dispositivos. |
| Documentos | `lib/modules/local_modules.dart` | Parcial local: crear/editar notas Markdown y texto, importar archivos, buscar y eliminar. Vista previa de PDF/Office, adjuntar/compartir y sincronización segura pendientes. |
| Música | `lib/modules/local_modules.dart` | Parcial local: importar y conservar biblioteca entre sesiones, reproducir audio, buscar por nombre en biblioteca aún pendiente, barra de progreso, aleatorio, repetición y eliminar. Playlists y sincronización pendientes. |
| Descargas y ajustes | `lib/modules/local_modules.dart` | Parcial local: descargas HTTP/HTTPS con progreso/cancelación, archivos persistentes y eliminación; preferencias locales de idioma, apariencia, sonidos y notificaciones; muestra la cuenta autenticada y permite cerrar sesión con confirmación. Abrir/compartir archivos, descargas en segundo plano e integración de preferencias con el tema/idioma global pendientes. |

## Hallazgos técnicos que deben resolverse antes de ampliar funciones

1. **Endpoints de Sara no uniformes.** En el código inspeccionado, chat/tareas y navegador tienen valores predeterminados de Sara staging, mientras análisis de imagen/video y credenciales contienen valores predeterminados de producción. El README describe una política de producción y validación de host distinta. No asumir que el entorno efectivo es staging o producción: verificar cada constructor, validación, compile-time define y llamada HTTP. No cambiar endpoints hasta acordar y probar la matriz de entornos.
2. **Supabase permanece fijo.** El código de medios de Chat usa el proyecto Supabase configurado actualmente. Esta hoja de ruta no propone cambiar esa URL. No introducir una segunda URL ni variables que la sobrescriban.
3. **Compatibilidad de datos.** Chat utiliza Firebase Realtime Database como escritura primaria y Firestore como compatibilidad de lectura. Social usa rutas existentes de RTDB. Las funciones nuevas deben ajustarse al esquema real de Beta; no inventar rutas ni migrar datos.
4. **Cobertura de pruebas.** Los tests descritos en README son mock-only y no prueban autenticación real, cargas, notificaciones, Mapbox ni llamadas reales al Worker. Distinguir siempre pruebas automatizadas de pruebas físicas/integración.
5. **Configuración móvil.** La configuración Android Firebase y los identificadores registrados deben verificarse antes de afirmar que un Release está listo. iOS requiere revisar firma, APNs y capabilities por separado.

## Orden de implementación propuesto

### Fase 0 — Base segura y paridad de entornos
- Confirmar inventario de rutas, modelos, repositorios, permisos y reglas de Firebase.
- Revisar endpoints de Sara por pantalla y documentar matriz de entorno sin cambiarlos todavía.
- Confirmar que Supabase sigue usando exactamente el proyecto configurado actualmente.
- Añadir pruebas unitarias para contratos y configuración, sin llamadas a producción.

### Fase 1 — Documentos, Música, Descargas y Ajustes
- Diseñar cada módulo contra las funciones existentes de OmniStudio Beta y sus contratos reales.
- Documentos: listado, crear/editar, guardar, adjuntar, compartir y sincronizar según permisos.
- Música: biblioteca, reproducción y proyectos; no asumir derechos ni proveedores externos.
- Descargas: tareas, progreso, almacenamiento local, permisos y gestión de archivos.
- Ajustes: perfil, idioma, privacidad, notificaciones, seguridad y cierre de sesión.
- Implementar por separado y probar antes de conectar cada módulo al menú.

### Fase 2 — Social
- Cargas de fotos/videos con autorización por UID y límites.
- Comentarios, perfiles, seguimiento, visibilidad e historias.
- Reacciones y notificaciones consistentes con el esquema existente.
- Pruebas de aislamiento entre dos usuarios.

### Fase 3 — Chat
- Notas de voz, reacciones, estados de entrega/lectura, typing/presence.
- Llamadas y administración de grupos/canales.
- Compatibilidad con los mensajes y canales existentes.
- Pruebas de permisos, cargas y aislamiento.

### Fase 4 — Sara IA
- Resolver la matriz de endpoints y validación de host.
- Verificar chat, historial, navegador, análisis multimedia, credenciales y tareas.
- Revisar consentimiento y confirmación para operaciones externas sensibles.
- Verificar notificaciones de tareas sin depender de que la app permanezca abierta.

### Fase 5 — Mapas y notificaciones
- Validar Mapbox y permisos GPS en Android/iOS.
- Validar FCM en Android y APNs en iOS con dispositivos reales.
- Verificar navegación desde notificaciones.

### Fase 6 — Release y aceptación
- Ejecutar analyze, tests y builds Android Release/iOS Release.
- Probar autenticación, módulos, permisos y persistencia.
- Probar que ninguna carga de medios se desvía del proyecto Supabase actualmente configurado.
- Entregar evidencias de pipelines y artefactos; no declarar pruebas que no se hayan ejecutado.

## Criterios para cerrar cada módulo

Un módulo solo se marca como completado cuando tiene UI funcional, repositorio real, validación de identidad/autorización, manejo de errores y estados vacíos/carga, pruebas automatizadas y una prueba de integración o dispositivo cuando dependa de servicios/plataforma. Una pantalla provisional no cuenta como función implementada.


## Update — release/security gate (2026-11-20)

- Flutter pipeline `3095343744`: quality passed; Android staging Debug build passed and uploaded an artifact. The manual signed Android staging job `18231202881` was started separately and is pending; no signed APK is verified until that job succeeds and the APK signer certificate is checked.
- iOS: shared Flutter modules and the native AVFoundation/MediaPipe plugin exist. Codemagic signed staging and manual TestFlight workflows are configured in `codemagic.yaml`, but no Codemagic execution or signed IPA artifact has been verified here. Apple signing credentials/capabilities and physical-device testing remain required.
- Module parity remains partial as listed in the inventory above. Do not convert roadmap items to complete based solely on a screen or a shared Flutter code path.
- Sara Vault remains fail-closed: pre-credential JPEG only; no live video, no real credential decryption/fill/submit, and HTTP 423 remains mandatory. Northflank environment wiring, Worker deployment of the latest screenshot relay and end-to-end synthetic callback verification are pending.
- No production deploy, store publication, TestFlight submission or real credential use is authorized by this staging work.


## iOS implementation increment — 2026-11-20

Completed in the shared/iOS code path: system share-sheet export for local documents/music/downloads; device-local music playlists (create, filter, add tracks, delete); AVFoundation/MediaPipe camera lifecycle pause/resume on app background/foreground with explicit-stop semantics. These changes do not add cloud sync or backend writes.

Still blocked by missing trusted backend contracts/capabilities: chat voice-note storage, delivery/read receipts, typing/presence, calls and channel/group administration; Social private media upload/playback, comments, follow/profile/visibility and stories; document cloud sync and full PDF/Office rendering; true background downloads; app-wide locale/theme application; APNs signing/configuration and physical iPhone acceptance. Do not mark these complete until their existing Beta schemas/rules and service contracts are inspected, per-user authorization is verified, and integration/device tests pass.
