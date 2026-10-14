# Fase 2 — Recibos de entrega y lectura

**Estado:** contrato de recibos y pruebas con datos falsos preparados en rama aislada; pendientes de ejecución. No se han habilitado escrituras nuevas desde Flutter ni se han escrito datos en Firebase real; tampoco se modificaron o desplegaron reglas.

## Resultado del CI previo

El CI #104 pasó en modo mocks. Solo se ejecutó `mock-tests`; los builds y TestFlight quedaron omitidos. Esto valida análisis y pruebas falsas, no el funcionamiento de Firebase en un dispositivo.

## Hallazgos de compatibilidad

- **Flutter:** RTDB es el almacén principal de mensajes. La rama de Fase 2 ahora modela `deliveryStatus`, `sentTimestamp`, `deliveredTimestamp`, `seenTimestamp` y `seenBy`; los mapas de mensajes nuevos incluyen sus valores iniciales y hay funciones puras para preparar parches de entrega/lectura. Aún no hay escritura de recibos desde el repositorio ni integración automática con la pantalla.
- **Android:** al enviar un mensaje lo guarda en RTDB y Firestore. La rutina de entrega (`entregado`) actualiza Firestore solamente; la rutina de lectura (`visto`) actualiza RTDB y Firestore. El actualizador directo también intenta ambos, ocultando errores de cada destino. Los estados pueden divergir y Flutter no recibe en su stream RTDB una entrega que solo se guardó en Firestore.
- **Reglas RTDB:** `chats/$chatId` autoriza lectura y escritura a cualquier usuario autenticado, sin comprobar membresía del canal. No es seguro habilitar escrituras cliente de recibos en datos reales con ese alcance.
- **Reglas Firestore:** no se encontró un archivo de reglas versionado en el repositorio Android consultado; esto no permite concluir si hay reglas desplegadas en Firebase Console.

## Dirección propuesta para el borrador

- Usar **RTDB como fuente principal** de recibos, coherente con el stream y las nuevas escrituras de mensajes en Flutter.
- Mantener Firestore como compatibilidad de lectura mientras se acuerda la transición; evitar tratar dos escrituras no atómicas como una única fuente de verdad.
- Conservar inicialmente el contrato existente de estado y marcas de tiempo (`enviado`, `entregado`, `visto`; marcas de envío/entrega/lectura y `seenBy`), documentando su límite actual para grupos: el estado es global y `seenBy` es una cadena de correos, no recibos individuales por UID.

## Bloqueo antes de habilitar escrituras reales

Antes de activar recibos desde clientes o probarlos con datos reales, hace falta restringir las escrituras por membresía autenticada del canal y verificar el contrato con datos falsos o emulador. Cualquier cambio o despliegue de reglas requiere autorización explícita. La prueba de dispositivos iOS seguirá siendo por TestFlight, separada de estas pruebas mock.

## Preparado en la rama, todavía sin ejecutar

- `test/chat_receipt_schema_test.dart` cubre valores iniciales de mensajes, lectura de registros nuevos y legacy, cambios monotónicos/idempotentes y lectores duplicados.
- Los parches de entrega/lectura son funciones puras: no llaman a Firebase y requieren identidad/timestamps válidos.
- El CI #104 pasó antes de estos cambios de Fase 2; sus resultados no validan aún este contrato.

## Siguiente trabajo en esta rama

1. Ejecutar las pruebas mock con autorización explícita.
2. Diseñar métodos del repositorio y una integración de pantalla que no emita recibos fuera de los casos correctos.
3. Alinear la ruta Android/Flutter y preparar pruebas de autorización antes de proponer activar las escrituras.