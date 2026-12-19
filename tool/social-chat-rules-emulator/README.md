# Pruebas aisladas de reglas para solicitudes de chat

Este directorio usa un proyecto Firebase Emulator ficticio (`demo-omni-social-rules`) y reglas mínimas dedicadas. **No apunta al proyecto Firebase real y no despliega reglas.**

## Ejecutar

Requiere Node.js 20 o superior y Java instalado para Firebase Database Emulator:

```bash
npm install
npm run test:chat-rules
```

El comando inicia únicamente el emulador local de Realtime Database, ejecuta las pruebas y lo apaga al terminar. No ejecuta Android/iOS builds ni usa credenciales Firebase reales.

## Alcance

Las pruebas cubren creación por solicitante, lectura por participantes, rechazo de terceros, inmutabilidad del solicitante, respuesta única del destinatario, inmutabilidad del mensaje y fecha de creación, perfil público requerido, UID falsificado, auto-solicitud, campos adicionales y eliminación por participantes.

Estas reglas son una especificación de prueba aislada. Antes de integrarlas en el archivo completo de Staging deben revisarse junto con todas las reglas existentes y pasar esta suite. No habilitan todavía la UI ni crean conversaciones privadas.
