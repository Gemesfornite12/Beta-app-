# Propuesta: solicitudes de chat privado en Firebase Realtime Database

**Estado:** diseño pendiente de aprobación y despliegue.  
**Entorno:** Staging.  
**Reglas activas:** no modificadas por este documento.  
**Compatibilidad:** no sustituye `social_test/followRequests` ni reutiliza el nodo global `chats`.

## Hallazgo de seguridad

La copia de reglas del proyecto (`Readme.md.firebace.rules`) concede `.read` a cualquier usuario autenticado en `chats` y `.write` a cualquier usuario autenticado en cada `chats/$chatId`. Firebase Realtime Database aplica las concesiones de reglas de un nodo padre a sus descendientes; por eso no se puede hacer privado un canal agregando una regla más restrictiva debajo de ese permiso amplio.

`social_test/followRequests/$targetUid/$requesterUid` es el flujo de seguimiento. Sus estados y validaciones representan seguimiento, no consentimiento para iniciar una conversación. No debe usarse para solicitudes de chat.

## Contrato propuesto para solicitudes

Ruta nueva, separada del nodo `chats`:

```text
social_test/chatRequests/{targetUid}/{requesterUid}
```

Payload:

```json
{
  "requesterUid": "Firebase Auth UID de quien solicita",
  "targetUid": "Firebase Auth UID del destinatario",
  "status": "pending",
  "message": "Hola, me gustaría conversar",
  "createdAt": 1790000000000,
  "updatedAt": 1790000000000
}
```

Reglas de negocio:

1. Solo una sesión autenticada puede enviar la solicitud.
2. No se permiten solicitudes a sí mismo.
3. El solicitante solo puede crear la solicitud en estado `pending`; no puede aceptarla ni modificarla después.
4. El destinatario puede cambiar únicamente el estado a `accepted` o `rejected`; UID y fecha de creación permanecen inmutables.
5. Solo el solicitante y el destinatario pueden leer la solicitud.
6. Solo uno de los participantes puede eliminarla.
7. El texto es opcional y tiene un límite de 500 caracteres.
8. La UI no debe afirmar que la solicitud fue enviada hasta recibir confirmación de Firebase.

## Reglas propuestas (NO desplegadas)

Este fragmento es una base de revisión, no una instrucción para aplicarlo directamente. Debe integrarse y probarse con el archivo completo de reglas y Firebase Emulator antes de cualquier despliegue.

```json
{
  "chatRequests": {
    "$targetUid": {
      "$requesterUid": {
        ".read": "auth != null && (auth.uid == $targetUid || auth.uid == $requesterUid)",
        ".write": "auth != null && ((auth.uid == $requesterUid && !data.exists() && newData.exists() && $requesterUid != $targetUid && newData.child('requesterUid').val() == auth.uid && newData.child('targetUid').val() == $targetUid && newData.child('status').val() == 'pending' && root.child('social_test').child('profiles').child($targetUid).child('visibility').val() == 'public') || (auth.uid == $targetUid && data.exists() && newData.exists() && newData.child('requesterUid').val() == data.child('requesterUid').val() && newData.child('targetUid').val() == data.child('targetUid').val() && newData.child('createdAt').val() == data.child('createdAt').val() && (newData.child('status').val() == 'accepted' || newData.child('status').val() == 'rejected')) || (!newData.exists() && (auth.uid == $targetUid || auth.uid == $requesterUid)))",
        ".validate": "!newData.exists() || (newData.hasChildren(['requesterUid', 'targetUid', 'status', 'createdAt', 'updatedAt']) && newData.child('requesterUid').val() == $requesterUid && newData.child('targetUid').val() == $targetUid && $requesterUid != $targetUid && (newData.child('status').val() == 'pending' || newData.child('status').val() == 'accepted' || newData.child('status').val() == 'rejected') && newData.child('createdAt').isNumber() && newData.child('updatedAt').isNumber() && (!newData.child('message').exists() || (newData.child('message').isString() && newData.child('message').val().length <= 500)))"
      }
    }
  }
}
```

Antes de usar este fragmento hay que revisar los detalles de validación de actualizaciones parciales en RTDB y agregar validaciones que impidan campos adicionales o cambios no autorizados. Los tests deben cubrir creación, lectura cruzada, modificación por solicitante, respuesta por destinatario, UID falsificado, auto-solicitud, eliminación y payload inválido.

## Conversación privada después de aceptar

La aceptación de una solicitud no debe escribir en el nodo global `chats`. Para privacidad real se necesita un espacio separado, por ejemplo `privateChats/{chatId}`, cuya regla de lectura y escritura compruebe la participación del UID autenticado y mantenga inmutables los dos participantes. Los mensajes deben estar bajo ese canal y validar `senderUid == auth.uid`. También se necesita definir cómo se genera y comparte un ID estable del canal para evitar duplicados.

La aplicación Flutter no debe activar el botón de envío ni crear canales privados hasta que:
- Las reglas revisadas estén desplegadas en Staging con aprobación explícita.
- Firebase Emulator demuestre aislamiento entre usuarios.
- Exista un contrato de creación de canal aceptado y probado.
- Las pruebas Flutter cubran estados pendiente, aceptada, rechazada, error y sesión cambiada.

## Alcance de este cambio

Este documento no modifica reglas de Firebase, datos, canales, Storage, Supabase ni Production. Tampoco envía solicitudes reales. La búsqueda de perfiles públicos implementada en la rama puede continuar funcionando de forma independiente.
