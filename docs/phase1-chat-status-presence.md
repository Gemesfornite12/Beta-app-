# Fase 1 — borrador de estados y presencia en Chat

**Estado:** borrador de código para escritura/presencia. Esta rama parte del build 100 (`d9baf380327e71cdd62e4c2a33320d43c5c83243`) y no modifica `main`, reglas de Firebase ni datos en vivo. No se ha compilado ni ejecutado en dispositivo.

## Corrección del inventario

El código Flutter de esta base ya integra autenticación, mensajes de texto y medios, notas de voz con reproducción y reacciones. El README de esta revisión está desactualizado respecto a notas de voz y reacciones; no se deben volver a implementar esas funciones como si faltaran. El error `not-initialized` sigue bloqueando la validación en dispositivo.

## Contrato Android observado

- Indicador de escritura: `typing/{chatId}/{emailSeguro}` con el nombre visible como valor; `emailSeguro` reemplaza `.` por `_`. Se elimina la entrada al dejar de escribir.
- Presencia: `presence/{chatId}/{emailSeguro}` con `email`, `name` y `lastActive` en milisegundos. Android considera activa una presencia de menos de 120 segundos.
- Mensajes: el modelo Kotlin reconoce `deliveryStatus`, `sentTimestamp`, `deliveredTimestamp`, `seenTimestamp` y `seenBy`. El envío Flutter ya guarda `deliveryStatus: enviado` y `sentTimestamp`.

## Borrador de implementación iOS

- Añadidos métodos al repositorio Flutter para leer/escribir typing y presencia con la identidad autenticada y los paths existentes.
- Presencia se actualiza al abrir una conversación y cada 60 segundos mientras la conversación permanece en primer plano; al reanudar la app se refresca, y en segundo plano se detienen el heartbeat y typing para que la entrada caduque según el límite Android de 120 segundos. Typing se retira al dejar de escribir, enviar, salir del canal, pasar a segundo plano o cerrar la pantalla. Los indicadores excluyen al usuario actual y filtran presencia con más de 120 segundos.
- Añadidos decodificadores testeables para claves de correo, usuarios escribiendo y presencia reciente; hay una prueba unitaria para datos válidos, propios, repetidos, malformados y expirados, y una prueba widget con repositorio falso para heartbeat, pausa/reanudación y limpieza de typing.
- Aún pendientes: estados entregado/visto y confirmaciones de lectura. Android actual marca vistos por Firestore; Flutter mantiene Firestore de solo lectura, así que falta acordar una única fuente de verdad antes de escribir recibos.

## Bloqueos de seguridad y compatibilidad

- Las reglas revisadas permiten lectura/escritura a cualquier usuario autenticado en `chats`, `typing` y `presence`; no restringen por pertenencia al canal. El borrador no debe desplegar nuevas escrituras en producción hasta que exista autorización de membresía del lado servidor.
- Android actualmente marca mensajes vistos mediante Firestore; el repositorio Flutter mantiene Firestore en modo solo lectura y escribe mensajes nuevos en RTDB. Antes de activar recibos de lectura para ambas plataformas, hay que acordar y probar una única fuente de verdad compatible.
- Llamadas 1:1 y administración de grupos no forman parte de este borrador: las llamadas requieren portar WebRTC y compilar/probar las plataformas; la administración de grupos requiere autorización del creador validada del lado servidor.

## Validación pendiente

- No se ejecutó CI ni se hicieron escrituras en Firebase.
- Este entorno no tiene Flutter/Dart, así que cualquier implementación debe compilarse y probarse antes de integrar o distribuir.
- Mantener el siguiente CI sujeto a autorización explícita del usuario.
