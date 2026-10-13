# Fase 1 — borrador de estados y presencia en Chat

**Estado:** especificación previa a implementación. Esta rama parte del build 100 (`d9baf380327e71cdd62e4c2a33320d43c5c83243`) y no modifica `main`, reglas de Firebase ni datos en vivo.

## Corrección del inventario

El código Flutter de esta base ya integra autenticación, mensajes de texto y medios, notas de voz con reproducción y reacciones. El README de esta revisión está desactualizado respecto a notas de voz y reacciones; no se deben volver a implementar esas funciones como si faltaran. El error `not-initialized` sigue bloqueando la validación en dispositivo.

## Contrato Android observado

- Indicador de escritura: `typing/{chatId}/{emailSeguro}` con el nombre visible como valor; `emailSeguro` reemplaza `.` por `_`. Se elimina la entrada al dejar de escribir.
- Presencia: `presence/{chatId}/{emailSeguro}` con `email`, `name` y `lastActive` en milisegundos. Android considera activa una presencia de menos de 120 segundos.
- Mensajes: el modelo Kotlin reconoce `deliveryStatus`, `sentTimestamp`, `deliveredTimestamp`, `seenTimestamp` y `seenBy`. El envío Flutter ya guarda `deliveryStatus: enviado` y `sentTimestamp`.

## Trabajo propuesto para iOS

- Añadir streams y métodos al repositorio Flutter para presencia y escritura, usando solo la identidad autenticada y los paths existentes.
- Actualizar presencia al abrir una conversación; activar escritura al introducir texto y retirarla al enviar, salir del canal o cerrar la pantalla. Evitar mostrar al usuario su propio indicador.
- Añadir los campos de estado al modelo Flutter y mostrar el estado de los mensajes propios.
- Marcar como vistos solo mensajes entrantes, con el UID/email autenticado y timestamps; no cambiar mensajes ajenos fuera del canal abierto.
- Añadir pruebas con repositorios falsos para decodificación, filtros de presencia expirada, exclusión del propio usuario y transiciones de estado.

## Bloqueos de seguridad y compatibilidad

- Las reglas revisadas permiten lectura/escritura a cualquier usuario autenticado en `chats`, `typing` y `presence`; no restringen por pertenencia al canal. El borrador no debe desplegar nuevas escrituras en producción hasta que exista autorización de membresía del lado servidor.
- Android actualmente marca mensajes vistos mediante Firestore; el repositorio Flutter mantiene Firestore en modo solo lectura y escribe mensajes nuevos en RTDB. Antes de activar recibos de lectura para ambas plataformas, hay que acordar y probar una única fuente de verdad compatible.
- Llamadas 1:1 y administración de grupos no forman parte de este borrador: las llamadas requieren portar WebRTC y compilar/probar las plataformas; la administración de grupos requiere autorización del creador validada del lado servidor.

## Validación pendiente

- No se ejecutó CI ni se hicieron escrituras en Firebase.
- Este entorno no tiene Flutter/Dart, así que cualquier implementación debe compilarse y probarse antes de integrar o distribuir.
- Mantener el siguiente CI sujeto a autorización explícita del usuario.
