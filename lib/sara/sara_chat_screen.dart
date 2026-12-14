import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:url_launcher/url_launcher.dart';

import 'agentready_chat_routing.dart';
import 'composio_chat_routing.dart';
import 'sara_browser_screen.dart';
import 'sara_desktop_session_screen.dart';
import 'sara_code_screen.dart';
import 'sara_crypto_generator_screen.dart';
import 'sara_connection_diagnostics_screen.dart';
import 'sara_mcp_connections_screen.dart';
import 'sara_image_analysis_screen.dart';
import 'sara_tasks_screen.dart';
import 'sara_video_analysis_screen.dart';
import 'sara_web_credentials_screen.dart';
import 'sara_composio_platforms_screen.dart';
import 'sara_vault_screen.dart';

/// Conversational Sara interface for Android and iOS.
/// Conversations are persisted by the authenticated Cloudflare Worker.
class SaraChatScreen extends StatefulWidget {
  const SaraChatScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.externalUrlLauncher,
    this.onOpenModule,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final Future<bool> Function(Uri uri)? externalUrlLauncher;
  final ValueChanged<String>? onOpenModule;

  static const String apiBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  static String get environmentLabel {
    final host = Uri.parse(apiBaseUrl).host;
    return host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'
        ? 'Staging'
        : 'ProducciÃ³n';
  }

  @override
  State<SaraChatScreen> createState() => _SaraChatScreenState();
}

class _SaraChatMessage {
  const _SaraChatMessage({
    required this.text,
    required this.fromSara,
    this.approvalPrompt,
    this.sessionId,
    this.targetUrl,
  });
  final String text;
  final bool fromSara;
  final String? approvalPrompt;
  final String? sessionId;
  final String? targetUrl;
}

class _SaraConversation {
  const _SaraConversation({required this.id, required this.title, required this.createdAt});
  final String id;
  final String title;
  final String createdAt;
}

class _SaraChatScreenState extends State<SaraChatScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraChatScreen.apiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_SaraChatMessage> _messages = [];
  String? _conversationId;
  String? _activeE2BSessionId;
  String? _activeE2BPageUrl;
  String _conversationTitle = 'Sara';
  String? _error;
  bool _sending = false;
  bool _webSearch = false;

  @override
  void dispose() {
    _composer.dispose();
    _scroll.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesiÃ³n para conversar con Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    const allowedHosts = {
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
    };
    if (_baseUri.scheme != 'https' ||
        !allowedHosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('La direcciÃ³n del servidor de Sara no es vÃ¡lida.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 120))
        : method == 'PATCH'
            ? await _client.patch(uri, headers: headers, body: jsonEncode(body))
                .timeout(const Duration(seconds: 30))
            : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolviÃ³ una respuesta invÃ¡lida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      final stage = decoded['stage'] is String
          ? decoded['stage'] as String
          : decoded['e2b_stage'] is String
              ? decoded['e2b_stage'] as String
              : null;
      final details = <String>[code, if (stage != null) 'etapa=$stage'].join(' · ');
      throw StateError('Sara respondiÃ³: $details (${response.statusCode}).');
    }
    return decoded;
  }


  bool _isCustomMcpRegistrationRequest(String prompt) {
    final value = prompt.trim().toLowerCase().replaceAllMapped(
      RegExp(r'\b(?:quirio|quiro|qiero|quero|kiero|costum|custommcp)\b'),
      (_) => 'custom',
    );
    final mentionsMcp = RegExp(r'\bmcp\b').hasMatch(value);
    final connectIntent = RegExp(r'\b(?:conectar|conecta|conectes|vincular|vincula|agregar|registrar|add|connect|custom|personalizado)\b').hasMatch(value);
    if (!mentionsMcp || !connectIntent) return false;
    final namesConfiguredNorthflank = RegExp(r'\bnorthflank\b').hasMatch(value);
    final explicitlyWantsComposio = RegExp(r'\b(?:composio|custom|personalizado)\b').hasMatch(value);
    return !namesConfiguredNorthflank || explicitlyWantsComposio;
  }

  String? _composioConnectToolkit(String prompt) {
    final value = prompt.trim().toLowerCase().replaceAllMapped(
      RegExp(r'\b(?:quirio|quiro|qiero|quero|kiero)\b'),
      (_) => 'quiero',
    );
    final startsWithConnectIntent = RegExp(
      r'^(?:(?:sara)[, ]*)?(?:(?:quiero|necesito|quisiera)\s+(?:que\s+)?(?:conectar|conectes|vincular|vincules)|(?:conecta|conectar|vincula|vincular))\b',
    ).hasMatch(value);
    if (!startsWithConnectIntent ||
        !RegExp(r'\b(?:gmail|google\s+mail)\b').hasMatch(value) ||
        RegExp(r'\b(?:mcp|northflank)\b').hasMatch(value)) {
      return null;
    }
    return 'gmail';
  }

  Future<void> _startComposioAuthorization(String toolkit, String prompt) async {
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/connect',
          method: 'POST', body: const {});
      final rawRedirect = result['redirect_url'];
      final redirect = rawRedirect is String ? Uri.tryParse(rawRedirect) : null;
      if (redirect == null || redirect.scheme != 'https' ||
          !const {'app.composio.dev', 'connect.composio.dev'}.contains(redirect.host) ||
          redirect.userInfo.isNotEmpty) {
        throw StateError('Sara no recibió un enlace de autorización seguro de Composio.');
      }
      final opened = widget.externalUrlLauncher != null
          ? await widget.externalUrlLauncher!(redirect)
          : await launchUrl(redirect, mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir la autorización de Gmail.');
      if (mounted) {
        setState(() => _messages.add(const _SaraChatMessage(
          text: 'Abrí el flujo de autorización de Gmail con Composio. Falta que apruebes el acceso en el navegador; todavía no puedo marcar Gmail como conectado. Cuando termines, vuelve y pregúntame «¿Gmail quedó conectado?» para verificarlo con el backend.',
          fromSara: true,
        )));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Bad state: ', '');
          _messages.removeLast();
          _composer.text = prompt;
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
    }
  }

  bool _isConnectionGuideRequest(String prompt) {
    final value = prompt.trim().toLowerCase().replaceAllMapped(
      RegExp(r'\b(?:quirio|quiro|qiero|quero|kiero)\b'),
      (_) => 'quiero',
    );
    return RegExp(
      r'^(?:(?:sara)[, ]*)?(?:(?:quiero|necesito|quisiera)\s+(?:que\s+)?(?:conectes|vincules|integres|conectar|vincular|integrar)|(?:ay[uú]dame a|me ayudas a)\s+(?:conectar|vincular|integrar)|(?:conecta|conectar|vincula|vincular|integra|integrar))\b',
    ).hasMatch(value);
  }

  String _connectionGuidePrompt(String prompt) => [
    prompt,
    'Responde como la guía de conexiones de Sara para una persona sin conocimientos técnicos.',
    'Investiga la documentación oficial actual del servicio mediante búsqueda web cuando esté disponible.',
    'Entiende errores de escritura frecuentes en solicitudes claras; por ejemplo, «quirio conectar Gmail» significa «quiero conectar Gmail».',
    'Respeta la vía que nombra la persona: «Gmail con Composio» inicia el flujo real de autorización OAuth de Gmail; «MCP Northflank» consulta en vivo el MCP ya configurado. No confundas Composio con MCP. Para Northflank, informa si la consulta real respondió y aclara que eso verifica el MCP de Staging, pero no agrega una cuenta MCP nueva.',
    'Da ejemplos concretos usando el servicio y la vía mencionados. Verifica en fuentes oficiales si la conexión está disponible y qué pasos existen; si no puedes confirmarlo, dilo y no afirmes que ya está conectado.',
    'Explica en español sencillo con pasos numerados: qué sección consultar, dónde pulsar y qué permiso aceptar.',
    'Comprueba las integraciones disponibles usando únicamente el contexto confirmado de esta solicitud; no inventes conectores.',
    'Si no existe un conector disponible, compara la ruta oficial OAuth, MCP o API y explica cuál es la más sencilla y qué requiere desarrollo o aprobación.',
    'No solicites al usuario URLs técnicas, JSON, código ni configuración de servidores si no son imprescindibles.',
    'Nunca pidas contraseñas, códigos de verificación, tokens ni claves secretas en el chat. Indica que cualquier secreto debe introducirse únicamente en un formulario seguro de la aplicación.',
    'Esta solicitud es solo para orientar: no conectes cuentas, no modifiques configuraciones y no afirmes que la conexión se completó.',
    'Incluye enlaces a documentación oficial y diferencia claramente los pasos que el usuario puede hacer ahora de los que todavía requieren implementación o aprobación.',
    'Si falta información, haz una sola pregunta sencilla y no abrumes al usuario con términos técnicos.',
  ].join('\n');

  bool _isAgentReadyMcpSearchRequest(String prompt) =>
      isAgentReadyMcpSearchRequest(prompt);

  bool _isDirectTaskRequest(String prompt) {
    if (isConnectedProviderReadRequest(prompt) ||
        isComposioNaturalActionRequest(prompt)) return false;
    final value = prompt.trim().toLowerCase();
    const action = r'(?:crear|crea|haz|hacer|realiza|abre|abrir|entra|entrar|accede|acceder|navega|visita|revisa|comprueba|supervisa|supervisar|monitorea|monitorear|monitoriza|monitorizar|inspecciona|inspeccionar|observa|observar|registra|configura|descarga|sube|env[ií]a|reserva|compra|publica|elimina|actualiza|modifica|completa|rellena|busca|inicia|iniciar|instala|conecta|inicia sesi[oó]n|iniciar sesi[oó]n|login|log in)';
    if (RegExp('^(?:sara[, ]+)?$action\\b').hasMatch(value)) return true;
    if (RegExp('^(?:sara[, ]+)?(?:puedes|podr[ií]as|quiero que|necesito que|ay[uú]dame a|me ayudas a|por favor)\\b.*\\b$action\\b').hasMatch(value)) return true;
    return RegExp('^haz que sara\\b.*\\b$action\\b').hasMatch(value);
  }

  // Known GitLab project operations use the official provider API, not browser navigation.
  bool _isGitLabApiTask(String prompt) {
    final value = prompt.toLowerCase();
    final mentionsGitLab = RegExp(r'\bgitlab\b').hasMatch(value);
    final createsResource = RegExp(r'\b(?:crear|crea|creame|créame|haz|hacer|nuevo|nueva)\b').hasMatch(value);
    final projectResource = RegExp(r'\b(?:repostarios?|repositorios?|repo|proyectos?|proyecto|project)\b').hasMatch(value);
    return mentionsGitLab && createsResource && projectResource;
  }

  String _browserStartUrl(String prompt) {
    final explicit = _explicitTaskTargetUrl(prompt);
    if (explicit != null) return explicit;
    final value = prompt.toLowerCase();
    const destinations = <String, String>{
      'gmail': 'https://accounts.google.com/',
      'google': 'https://accounts.google.com/',
      'youtube': 'https://www.youtube.com/',
      'facebook': 'https://www.facebook.com/',
      'instagram': 'https://www.instagram.com/',
      'tiktok': 'https://www.tiktok.com/',
      'github': 'https://github.com/',
      'gitlab': 'https://gitlab.com/',
      'outlook': 'https://outlook.live.com/',
      'microsoft': 'https://login.microsoftonline.com/',
      'whatsapp': 'https://web.whatsapp.com/',
      'linkedin': 'https://www.linkedin.com/',
      'discord': 'https://discord.com/app',
      'amazon': 'https://www.amazon.com/',
      'twitter': 'https://x.com/',
    };
    for (final entry in destinations.entries) {
      if (RegExp(r'\b' + RegExp.escape(entry.key) + r'\b').hasMatch(value)) return entry.value;
    }
    final terms = prompt.replaceAll(RegExp(r'\b(?:sara|por favor|abre|abrir|entra|entrar|accede|acceder|inicia(?:r)? sesi[oó]n|login|supervisa|supervisar|navega|navegar)\b', caseSensitive: false), '').trim();
    return Uri.https('www.google.com', '/search', {'q': terms.isEmpty ? prompt : terms}).toString();
  }

  bool _isGmailManualLoginRequest(String prompt) {
    final value = prompt.toLowerCase();
    final mentionsGmail = RegExp(r'\b(?:gmail|google\s+(?:mail|correo)|correo\s+de\s+google)\b').hasMatch(value);
    final asksLogin = RegExp(r'\b(?:inicia(?:r)?\s+sesi[oó]n|accede(?:r)?|entra(?:r)?|login|log\s+in|abre(?:r)?\s+(?:mi\s+)?correo)\b').hasMatch(value);
    final accountCreation = RegExp(r'\b(?:crear|crea|registra)\b.*\b(?:cuenta|account)\b').hasMatch(value);
    return mentionsGmail && asksLogin && !accountCreation;
  }

  String? _explicitTaskTargetUrl(String prompt) {
    final match = RegExp(r'''https://[^\s<>"']+''', caseSensitive: false).firstMatch(prompt);
    if (match == null) return null;
    final raw = match.group(0)!.replaceFirst(RegExp(r'[),.]+$'), '');
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) return null;
    return uri.toString();
  }

  bool _isYouTubeComposioSearchRequest(String prompt) {
    final value = prompt.toLowerCase();
    final mentionsYouTube = RegExp(r'\b(?:youtube|youtu\.be)\b').hasMatch(value);
    final asksToSearch = RegExp(
      r'\b(?:busca(?:r|me)?|buscar|encuentra|encontrar|search|find|look\s+up)\b',
    ).hasMatch(value);
    final asksForVideoContent = RegExp(
      r'\b(?:videos?|canales?|channels?|shorts?|playlists?)\b',
    ).hasMatch(value);
    final explicitlyOpensBrowser = RegExp(
      r'\b(?:abre|abrir|supervisa|supervisar|navega|navegar|inspecciona|inspeccionar|observa|observar)\b',
    ).hasMatch(value);
    return mentionsYouTube && asksToSearch && asksForVideoContent &&
        !explicitlyOpensBrowser && _explicitTaskTargetUrl(prompt) == null;
  }

  bool _isYouTubeVideoAnalysisRequest(String prompt, String? targetUrl) {
    if (targetUrl == null) return false;
    final uri = Uri.tryParse(targetUrl);
    if (uri == null ||
        !{
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
          'youtu.be',
        }.contains(uri.host.toLowerCase())) {
      return false;
    }
    final value = prompt.toLowerCase();
    return RegExp(
      r'\b(?:analiza|analizar|expl[ií]ca(?:r|me)?|resume|resumir|describe|describir|qu[eé] pasa|qu[eé] ocurre|de qu[eé] trata|cu[eé]ntame|dime)\b',
    ).hasMatch(value);
  }

  bool _isExplicitSteelBrowserRequest(String prompt) =>
      RegExp(r'\b(?:steel(?:\s+browser)?|freestyle)\b', caseSensitive: false)
          .hasMatch(prompt);

  Future<void> _analyzeYouTubeUrl(String targetUrl, String prompt) async {
    final useSteel = _isExplicitSteelBrowserRequest(prompt);
    late final Map<String, dynamic> result;
    String? sessionId;
    if (useSteel) {
      // Steel is opt-in. Create the session and navigate explicitly before capture;
      // /v1/video/analyze alone cannot bootstrap a Steel session.
      await _request(
        '/v1/browser/steel/session',
        method: 'POST',
        body: {'action': 'create'},
      );
      await _request(
        '/v1/browser/steel/session',
        method: 'POST',
        body: {'action': 'navigate', 'url': targetUrl},
      );
      result = await _request(
        '/v1/video/analyze',
        method: 'POST',
        body: {
          'provider': 'steel',
          'url': targetUrl,
          'instructions': prompt,
          if (_conversationId != null) 'conversation_id': _conversationId,
        },
      );
    } else {
      final started = await _request(
        '/v1/browser/e2b/session/start',
        method: 'POST',
        body: {'url': targetUrl},
      );
      sessionId = started['session_id'] as String?;
      if (sessionId == null || sessionId.isEmpty) {
        throw StateError('Sara no pudo iniciar Chromium E2B para ese vídeo.');
      }
      _activeE2BSessionId = sessionId;
      _activeE2BPageUrl = targetUrl;
      result = await _request(
        '/v1/video/analyze',
        method: 'POST',
        body: {
          'provider': 'e2b',
          'session_id': sessionId,
          'url': targetUrl,
          'instructions': prompt,
          if (_conversationId != null) 'conversation_id': _conversationId,
        },
      );
    }
    final analysis = result['analysis'];
    final conversationId = result['conversation_id'];
    if (analysis is! String || analysis.trim().isEmpty) {
      throw StateError('Sara no pudo extraer fotogramas del vídeo.');
    }
    if (conversationId is String && conversationId.isNotEmpty) {
      _conversationId = conversationId;
    }
    if (mounted) {
      setState(() => _messages.add(_SaraChatMessage(
        text: useSteel
            ? 'Análisis de vídeo mediante Steel Browser ('
                '${result['frames_analyzed'] ?? 0} fotogramas):\n\n'
                '${result['answer'] ?? analysis}\n\n'
                'Transcripción completa: ${result['audio_transcription_complete'] == true ? "sí" : "no confirmada"}.'
            : 'Análisis visual del vídeo ('
                '${result['frames_analyzed'] ?? 0} fotogramas):\n\n'
                '$analysis\n\n'
                'Nota: el audio todavía no se ha analizado.',
        fromSara: true,
        sessionId: useSteel ? null : sessionId,
        targetUrl: targetUrl,
      )));
    }
  }
  bool _isSupervisedBrowserRequest(String prompt) {
    final value = prompt.toLowerCase();
    if (_explicitTaskTargetUrl(prompt) != null || _isGmailManualLoginRequest(prompt)) return true;
    final browserContext = RegExp(r'\b(?:navegador|browser|live\s*view|p[aá]gina\s+web|sitio\s+web|web|internet|sitio|website|login|log\s+in|inicia(?:r)?\s+sesi[oó]n|accede(?:r)?|entra(?:r)?|gmail|google|youtube|facebook|instagram|tiktok|github|gitlab|outlook|microsoft|whatsapp|linkedin|discord|amazon|twitter)\b').hasMatch(value);
    return browserContext && _isDirectTaskRequest(prompt);
  }

  bool _isGoogleAccountCreation(String prompt) {
    final value = prompt.toLowerCase();
    return (value.contains('google') || value.contains('gmail')) &&
        RegExp(r'\b(?:crear|crea|registra|abrir|abre)\b').hasMatch(value) &&
        RegExp(r'\b(?:cuenta|account|gmail)\b').hasMatch(value);
  }

  Future<void> _pickAndAnalyzeImage() async {
    if (_sending) return;
    try {
      final selected = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 80,
      );
      if (selected == null || !mounted) return;
      final bytes = await selected.readAsBytes();
      if (bytes.isEmpty || bytes.length > 950000) {
        throw StateError('La imagen supera el límite de tamaño. Elige una imagen más pequeña.');
      }
      setState(() {
        _sending = true;
        _error = null;
        _messages.add(_SaraChatMessage(text: '📷 Imagen adjunta: ${selected.name}', fromSara: false));
      });
      _jumpToBottom();
      final result = await _request('/v1/image/analyze', method: 'POST', body: {
        'instructions': 'Analiza esta imagen dentro de la conversación actual. Describe lo visible, identifica objetos y texto, y relaciona el resultado con la página web que Sara esté observando si existe una sesión activa. Separa observaciones de inferencias.',
        'image_data_url': 'data:image/jpeg;base64,${base64Encode(bytes)}',
        if (_conversationId != null) 'conversation_id': _conversationId,
        if (_activeE2BSessionId != null && _activeE2BPageUrl != null) ...{
          'session_id': _activeE2BSessionId,
          'url': _activeE2BPageUrl,
        },
      });
      final analysis = result['analysis'];
      final conversationId = result['conversation_id'];
      if (analysis is! String || analysis.trim().isEmpty) {
        throw StateError('Sara no devolvió el análisis de la imagen.');
      }
      if (conversationId is String && conversationId.isNotEmpty) {
        _conversationId = conversationId;
      }
      final pageIncluded = result['page_context_included'] == true;
      if (mounted) {
        setState(() => _messages.add(_SaraChatMessage(
          text: analysis + (pageIncluded ? '\n\nTambién analicé la página web abierta en Chromium.' : ''),
          fromSara: true,
        )));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
    }
  }

  List<int> _videoSampleTimes(int durationMs) {
    const maxFrames = 32;
    if (durationMs <= 1) return [0];
    final count = durationMs < maxFrames ? durationMs : maxFrames;
    if (count <= 1) return [0];
    final last = durationMs - 1;
    return List<int>.generate(
      count,
      (index) => ((last * index) / (count - 1)).round(),
    ).toSet().toList()..sort();
  }

  Future<void> _pickAndAnalyzeVideo() async {
    if (_sending) return;
    try {
      final selected = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (selected == null || !mounted) return;
      final controller = VideoPlayerController.file(File(selected.path));
      Duration duration;
      try {
        await controller.initialize().timeout(const Duration(seconds: 30));
        duration = controller.value.duration;
      } finally {
        await controller.dispose();
      }
      if (duration <= Duration.zero) throw StateError('No se pudo leer la duración del vídeo.');
      setState(() {
        _sending = true;
        _error = null;
        _messages.add(_SaraChatMessage(
          text: '🎬 Vídeo adjunto: ${selected.name} · ${duration.inMinutes}:${duration.inSeconds.remainder(60).toString().padLeft(2, '0')}',
          fromSara: false,
        ));
      });
      _jumpToBottom();

      final times = _videoSampleTimes(duration.inMilliseconds);
      final frameData = <Map<String, dynamic>>[];
      for (final timeMs in times) {
        final bytes = await VideoThumbnail.thumbnailData(
          video: selected.path,
          imageFormat: ImageFormat.JPEG,
          timeMs: timeMs,
          maxWidth: 480,
          quality: 60,
        );
        if (bytes == null || bytes.isEmpty) {
          throw StateError('No se pudo extraer un fotograma del vídeo en ${timeMs}ms.');
        }
        frameData.add({
          'timestamp_ms': timeMs,
          'image_data_url': 'data:image/jpeg;base64,${base64Encode(bytes)}',
        });
      }

      final analyses = <String>[];
      var pageContextIncluded = false;
      for (var start = 0; start < frameData.length; start += 8) {
        final end = (start + 8 < frameData.length) ? start + 8 : frameData.length;
        final result = await _request('/v1/video/analyze', method: 'POST', body: {
          'instructions': 'Analiza este segmento de fotogramas del vídeo, en orden cronológico. Los fotogramas son muestras distribuidas a lo largo del vídeo. Describe escenas, acciones, objetos y texto visible; relaciona el contenido con la página web observada por Sara si existe contexto. No inventes audio ni diálogos.',
          'frames': frameData.sublist(start, end),
          if (_conversationId != null) 'conversation_id': _conversationId,
          if (_activeE2BSessionId != null && _activeE2BPageUrl != null) ...{
            'session_id': _activeE2BSessionId,
            'url': _activeE2BPageUrl,
          },
        });
        final analysis = result['analysis'];
        final conversationId = result['conversation_id'];
        if (analysis is! String || analysis.trim().isEmpty) {
          throw StateError('Sara no devolvió el análisis del segmento ${1 + (start ~/ 8)}.');
        }
        pageContextIncluded = pageContextIncluded || result['page_context_included'] == true;
        if (conversationId is String && conversationId.isNotEmpty) {
          _conversationId = conversationId;
        }
        analyses.add('Segmento ${1 + (start ~/ 8)} (fotogramas ${start + 1}–$end):\n$analysis');
      }

      final summary = [
        'Análisis de vídeo de ${times.length} fotogramas muestreados.',
        'El audio no se procesó; las conclusiones se basan únicamente en imágenes.',
        if (pageContextIncluded) 'También se analizó la página web abierta en Chromium junto con los fotogramas.',
        ...analyses,
      ].join('\n\n');
      if (mounted) {
        setState(() => _messages.add(_SaraChatMessage(
          text: summary,
          fromSara: true,
        )));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
    }
  }

  Future<void> _send() async {
    final prompt = _composer.text.trim();
    if (prompt.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _messages.add(_SaraChatMessage(text: prompt, fromSara: false));
      _composer.clear();
    });
    _jumpToBottom();
    final directBrowserUrl = _explicitTaskTargetUrl(prompt);
    final browserStartUrl = _isSupervisedBrowserRequest(prompt) ? _browserStartUrl(prompt) : directBrowserUrl;
    if (_isYouTubeComposioSearchRequest(prompt)) {
      try {
        final result = await _request('/v1/chat', method: 'POST', body: {
          'prompt': prompt,
          'web_search': false,
          if (_conversationId != null) 'conversation_id': _conversationId,
        });
        final answer = result['answer'];
        final conversationId = result['conversation_id'];
        if (answer is! String || answer.trim().isEmpty) {
          throw StateError('Sara no devolvió los resultados de la búsqueda de YouTube.');
        }
        if (conversationId is String && conversationId.isNotEmpty) {
          _conversationId = conversationId;
        }
        if (mounted) {
          setState(() => _messages.add(_SaraChatMessage(text: answer, fromSara: true)));
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _error = error.toString().replaceFirst('Bad state: ', '');
            _messages.removeLast();
            _composer.text = prompt;
          });
        }
      } finally {
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
      }
      return;
    }

    if (_isYouTubeVideoAnalysisRequest(prompt, directBrowserUrl)) {
      try {
        await _analyzeYouTubeUrl(directBrowserUrl!, prompt);
      } catch (error) {
        if (mounted) {
          setState(() {
            _error = error.toString().replaceFirst('Bad state: ', '');
            _messages.removeLast();
            _composer.text = prompt;
          });
        }
      } finally {
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
      }
      return;
    }

    if (_isCustomMcpRegistrationRequest(prompt)) {
      if (mounted) {
        setState(() => _messages.add(const _SaraChatMessage(
          text: 'Voy a abrir el registro de un MCP personalizado. Necesitarás la URL HTTPS pública y elegir el método de autenticación. Las claves no se escriben en este chat; si hace falta, Composio las pedirá en su flujo seguro.',
          fromSara: true,
        )));
        _open(Scaffold(
          appBar: AppBar(title: const Text('Sara · Servidor MCP personalizado')),
          body: SaraWebCredentialsScreen(
            uid: widget.uid, baseUri: _baseUri, client: widget.client,
            tokenProvider: widget.tokenProvider,
            externalUrlLauncher: widget.externalUrlLauncher,
          ),
        ));
      }
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
      return;
    }

    final composioToolkit = _composioConnectToolkit(prompt);
    if (composioToolkit != null) {
      await _startComposioAuthorization(composioToolkit, prompt);
      return;
    }

    if (isComposioActionPreparationRequest(prompt) &&
        !isComposioNaturalActionRequest(prompt)) {
      if (mounted) {
        setState(() => _messages.add(const _SaraChatMessage(
          text: 'Para preparar una acción de Composio, abrí el centro de Plataformas. Allí puedes elegir la herramienta, revisar sus argumentos y enviar una solicitud pendiente. Sara no ejecutará nada hasta que revises y apruebes esa solicitud; las acciones destructivas también requieren escribir CONFIRMO.',
          fromSara: true,
        )));
        _open(SaraComposioPlatformsScreen(
          uid: widget.uid,
          baseUri: _baseUri,
          client: widget.client,
          tokenProvider: widget.tokenProvider,
        ));
      }
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
      return;
    }

    final composioCatalogToolkit = composioToolCatalogToolkitFromPrompt(prompt);
    if (composioCatalogToolkit != null) {
      const toolkitLabels = <String, String>{
        'youtube': 'YouTube',
        'github': 'GitHub',
        'notion': 'Notion',
        'googlecalendar': 'Google Calendar',
        'slack': 'Slack',
        'gmail': 'Gmail',
      };
      final toolkitLabel = toolkitLabels[composioCatalogToolkit] ?? composioCatalogToolkit;
      try {
        final result = await _request(
          '/v1/integrations/composio/$composioCatalogToolkit/tools',
        );
        final rawItems = result['items'];
        if (rawItems is! List) {
          throw StateError('Composio devolvió un catálogo de herramientas inválido.');
        }
        final tools = rawItems.whereType<Map<String, dynamic>>().take(100).toList();
        final lines = tools.map((tool) {
          final name = (tool['name'] as String?)?.trim();
          final slug = (tool['slug'] as String?)?.trim() ??
              (tool['tool_slug'] as String?)?.trim() ?? '';
          final description = (tool['description'] as String?)?.trim();
          final label = name == null || name.isEmpty ? slug : name;
          return [
            '- $label',
            if (slug.isNotEmpty && slug != label) '  Slug: $slug',
            if (description != null && description.isNotEmpty)
              '  Descripción: ${description.replaceAll(RegExp(r'[\r\n]+'), ' ').substring(0, description.length > 240 ? 240 : description.length)}',
          ].join('\n');
        }).join('\n');
        final answer = tools.isEmpty
            ? 'Composio no devolvió herramientas para la sesión de $toolkitLabel. La cuenta puede estar conectada, pero el catálogo de esta sesión está vacío. No se ejecutó ninguna acción.'
            : 'Herramientas disponibles en la sesión de Composio · $toolkitLabel (solo consulta):\n\n$lines\n\nSe muestran ${tools.length} herramientas como máximo. Solo se consultó el catálogo; no se ejecutó, publicó, modificó ni eliminó nada.';
        if (mounted) {
          setState(() => _messages.add(_SaraChatMessage(text: answer, fromSara: true)));
        }
      } catch (error) {
        if (mounted) {
          setState(() => _messages.add(_SaraChatMessage(
            text: 'No pude consultar el catálogo de herramientas de $toolkitLabel en Composio: ${error.toString().replaceFirst('Bad state: ', '')}',
            fromSara: true,
          )));
        }
      } finally {
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
      }
      return;
    }

    if (_isConnectionGuideRequest(prompt)) {
      try {
        final result = await _request('/v1/chat', method: 'POST', body: {
          'prompt': _connectionGuidePrompt(prompt),
          'web_search': true,
          'request_mode': 'connection_guide',
          if (_conversationId != null) 'conversation_id': _conversationId,
        });
        if (result['status'] == 'approval_required') {
          if (mounted) {
            setState(() => _messages.add(const _SaraChatMessage(
              text: 'Puedo orientarte sobre cómo conectar ese servicio, pero no he realizado ninguna conexión ni cambio.',
              fromSara: true,
            )));
          }
        } else {
          final answer = result['answer'];
          final conversationId = result['conversation_id'];
          if (answer is! String || answer.trim().isEmpty) {
            throw StateError('Sara no pudo preparar la guía de conexión.');
          }
          if (conversationId is String && conversationId.isNotEmpty) {
            _conversationId = conversationId;
          }
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(text: answer, fromSara: true)));
          }
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _error = error.toString().replaceFirst('Bad state: ', '');
            _messages.removeLast();
            _composer.text = prompt;
          });
        }
      } finally {
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
      }
      return;
    }
    if (browserStartUrl != null &&
        _isSupervisedBrowserRequest(prompt) &&
        !_isGitLabApiTask(prompt)) {
      try {
        // Route browser requests through Sara's authenticated chat API so the Worker
        // creates and owns the persistent Freestyle/Playwright session.
        // Normalize every direct-URL task into an explicit supervised-browser
        // instruction. The app recognizes arbitrary wording from the URL, while
        // the Worker must receive an explicit supported start intent too.
        final browserPrompt = '$prompt\n\nAbre esta dirección en el navegador supervisado y muestra Live View: $browserStartUrl. La persona usuaria introducirá manualmente sus credenciales y códigos de verificación; no los solicites en el chat ni los envíes al modelo.';
        final result = await _request('/v1/chat', method: 'POST', body: {
          'prompt': browserPrompt,
          'web_search': _webSearch,
          if (_conversationId != null) 'conversation_id': _conversationId,
        });
        if (result['status'] == 'approval_required') {
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(
              text: 'Esta solicitud requiere autorización adicional. No se inició ninguna acción.',
              fromSara: true,
              approvalPrompt: prompt,
            )));
          }
        } else {
          final answer = result['answer'];
          final conversationId = result['conversation_id'];
          if (answer is! String || answer.trim().isEmpty) {
            throw StateError('Sara no devolvió el resultado de Freestyle.');
          }
          if (conversationId is String && conversationId.isNotEmpty) {
            _conversationId = conversationId;
          }
          final provider = result['provider'];
          final browser = result['browser'];
          final sessionId = result['session_id'];
          final verified =
              (provider == 'freestyle' && browser == 'chromium' &&
                  result['freestyle_verified'] == true) ||
              (provider == 'instabox' && browser == 'firefox' &&
                  result['instabox_verified'] == true);
          if (!verified || sessionId is! String || sessionId.trim().isEmpty) {
            throw StateError(
              'Sara no confirmó una sesión persistente de navegador. No abriré una sesión E2B alternativa.',
            );
          }
          _activeE2BSessionId = sessionId;
          _activeE2BPageUrl = browserStartUrl;
          final details = <String>[
            'Proveedor: ${provider == 'instabox' ? 'InstaBox' : 'Freestyle/Playwright'}',
            'Navegador: ${browser == 'firefox' ? 'Firefox' : 'Chromium'}',
            'Sesión persistente verificada: sí',
            'session_id: $sessionId',
          ];
          final displayText = '$answer\n\n${details.join('\n')}';
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(
              text: displayText,
              fromSara: true,
              sessionId: sessionId,
              targetUrl: browserStartUrl,
            )));
          }
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _error = error.toString().replaceFirst('Bad state: ', '');
            _messages.removeLast();
            _composer.text = prompt;
          });
        }
      } finally {
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
      }
      return;
    }
    if (_isAgentReadyMcpSearchRequest(prompt)) {
      try {
        final result = await _request(
          '/v1/chat',
          method: 'POST',
          body: {
            'prompt': prompt,
            'web_search': false,
            if (_conversationId != null) 'conversation_id': _conversationId,
          },
        );
        final answer = result['answer'];
        final conversationId = result['conversation_id'];
        if (answer is! String || answer.trim().isEmpty) {
          throw StateError('Sara no devolvió el resultado de la búsqueda MCP.');
        }
        if (conversationId is String && conversationId.isNotEmpty) {
          _conversationId = conversationId;
        }
        if (mounted) {
          setState(() => _messages.add(_SaraChatMessage(
            text: answer,
            fromSara: true,
          )));
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _error = error.toString().replaceFirst('Bad state: ', '');
            _messages.removeLast();
            _composer.text = prompt;
          });
        }
      } finally {
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
      }
      return;
    }
    try {
      final appAction = await _request(

        '/v1/app/actions/resolve',
        method: 'POST',
        body: {'prompt': prompt},
      );
      final action = appAction['action'];
      if (action is Map<String, dynamic> &&
          action['type'] == 'open_module' &&
          action['module'] is String) {
        final module = action['module'] as String;
        if (module == 'navigation_web') {
          if (mounted) {
            setState(() => _messages.add(const _SaraChatMessage(
              text: 'Abriendo Navegación Web mediante la API de Sara.',
              fromSara: true,
            )));
            _open(SaraBrowserScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
          }
        } else if (widget.onOpenModule != null &&
            const {'inicio', 'social', 'chat', 'mapas', 'documentos',
              'musica', 'descargas_ajustes', 'sara'}.contains(module)) {
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(
              text: 'Abriendo el módulo $module mediante la API de Sara.',
              fromSara: true,
            )));
            widget.onOpenModule!(module);
          }
        } else {
          throw StateError('El módulo solicitado no está disponible.');
        }
        if (mounted) setState(() => _sending = false);
        _jumpToBottom();
        return;
      }
    } catch (_) {
      // The app-action API is additive: if it is unavailable, keep normal chat
      // and task routing available instead of blocking the conversation.
    }
    if (_isDirectTaskRequest(prompt)) {
      final googleSignup = _isGoogleAccountCreation(prompt);
      final gitLabApiTask = _isGitLabApiTask(prompt);
      final targetUrl = googleSignup
          ? 'https://accounts.google.com/signup'
          : _explicitTaskTargetUrl(prompt);
      final canStartInBrowser = targetUrl != null && !gitLabApiTask;
      final canStartAutomatically = canStartInBrowser || gitLabApiTask;
      final initialMode = gitLabApiTask
          ? 'auto'
          : canStartInBrowser ? 'do_it_for_me' : 'guide';
      if (mounted) {
        setState(() => _messages.add(_SaraChatMessage(
          text: gitLabApiTask
              ? 'He reconocido una operación de GitLab. La enviaré mediante la API oficial, sin pedirte una URL. Sara solicitará tu autorización antes de crear el repositorio.'
              : canStartInBrowser
                  ? 'He reconocido una tarea para el navegador. La enviaré a Tareas autónomas; Sara te pedirá intervenir si aparece una verificación o una acción sensible.'
                  : 'He reconocido una tarea. Para que Sara pueda navegar automáticamente, indica el enlace HTTPS del sitio. Mientras tanto puedes prepararla en Tareas de Sara.',
          fromSara: true,
        )));
        _open(Scaffold(
          appBar: AppBar(title: const Text('Sara · Ejecutar tarea')),
          body: SaraTasksScreen(
            baseUri: _baseUri,
            initialExecutionMode: initialMode,
            initialPrompt: prompt,
            initialTargetUrl: gitLabApiTask ? null : targetUrl,
            autoStartTask: canStartAutomatically,
          ),
        ));
      }
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
      return;
    }
    try {
      final payload = <String, dynamic>{
        'prompt': prompt,
        'web_search': _webSearch,
        if (_conversationId != null) 'conversation_id': _conversationId,
      };
      final result = await _request('/v1/chat', method: 'POST', body: payload);
      if (result['status'] == 'approval_required') {
        if (mounted) {
          setState(() => _messages.add(_SaraChatMessage(
            text: 'Esta solicitud requiere autorizaciÃ³n adicional. No he ejecutado ninguna acciÃ³n. Puedes revisar la solicitud y enviarla a Tareas de Sara para que el servidor aplique su flujo de autorización.',
            fromSara: true,
            approvalPrompt: prompt,
          )));
        }
      } else {
        final answer = result['answer'];
        final conversationId = result['conversation_id'];
        if (answer is String && answer.startsWith('COMPOSIO_ACTION_PENDING:') &&
            _baseUri.host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev') {
          final action = jsonDecode(answer.substring('COMPOSIO_ACTION_PENDING:'.length));
          if (action is! Map<String, dynamic> ||
              action['toolkit'] is! String || action['tool_slug'] is! String ||
              action['arguments'] is! Map) {
            throw StateError('Sara detectó una acción, pero no pudo preparar una revisión segura. No se ejecutó.');
          }
          final toolkit = action['toolkit'] as String;
          final toolSlug = action['tool_slug'] as String;
          final toolName = action['name'] as String? ?? toolSlug;
          final arguments = Map<String, dynamic>.from(action['arguments'] as Map);
          if (conversationId is String && conversationId.isNotEmpty) {
            _conversationId = conversationId;
          }
          if (mounted) {
            setState(() => _messages.add(_SaraChatMessage(
              text: 'Detecté una acción de $toolkit: $toolName. No se ejecutó. Revisa los datos propuestos y decide si quieres prepararla; la ejecución requerirá tu aprobación posterior.',
              fromSara: true,
            )));
            _open(SaraComposioPlatformsScreen(
              uid: widget.uid,
              baseUri: _baseUri,
              client: widget.client,
              tokenProvider: widget.tokenProvider,
              initialToolkit: toolkit,
              initialToolSlug: toolSlug,
              initialArguments: arguments,
              initialToolName: toolName,
            ));
          }
          if (mounted) setState(() => _sending = false);
          _jumpToBottom();
          return;
        }
        if (answer is! String || answer.trim().isEmpty) {
          throw StateError('Sara no devolviÃ³ una respuesta.');
        }
        if (conversationId is String && conversationId.isNotEmpty) {
          _conversationId = conversationId;
        }
        if (mounted) setState(() => _messages.add(_SaraChatMessage(text: answer, fromSara: true)));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Bad state: ', '');
          _messages.removeLast();
          _composer.text = prompt;
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _jumpToBottom();
    }
  }

  void _newConversation() {
    setState(() {
      _conversationId = null;
      _activeE2BSessionId = null;
      _activeE2BPageUrl = null;
      _conversationTitle = 'Sara';
      _messages.clear();
      _error = null;
      _composer.clear();
    });
  }

  Future<void> _showHistory() async {
    try {
      final result = await _request('/v1/conversations');
      final rawItems = result['conversations'];
      if (rawItems is! List) throw StateError('La lista de conversaciones no es vÃ¡lida.');
      final conversations = rawItems.whereType<Map<String, dynamic>>().map((item) {
        return _SaraConversation(
          id: item['id'] as String,
          title: (item['title'] as String?)?.trim().isNotEmpty == true
              ? (item['title'] as String).trim()
              : 'ConversaciÃ³n sin tÃ­tulo',
          createdAt: item['created_at'] as String? ?? '',
        );
      }).toList();

      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Text('Historial de chats',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                Expanded(
                  child: conversations.isEmpty
                      ? const Center(child: Text('TodavÃ­a no tienes conversaciones guardadas.'))
                      : ListView.separated(
                          itemCount: conversations.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = conversations[index];
                            final selected = item.id == _conversationId;
                            return ListTile(
                              leading: Icon(selected ? Icons.chat : Icons.chat_bubble_outline),
                              title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(item.createdAt.isEmpty ? 'ConversaciÃ³n guardada' : item.createdAt),
                              trailing: selected ? const Icon(Icons.check_circle_outline) : null,
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _openConversation(item.id);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _openConversation(String id) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await _request('/v1/conversations/$id');
      final conversation = result['conversation'];
      final rawMessages = result['messages'];
      if (conversation is! Map<String, dynamic> || rawMessages is! List) {
        throw StateError('No se pudo recuperar esta conversaciÃ³n.');
      }
      final restored = <_SaraChatMessage>[];
      String? restoredSessionId;
      String? restoredPageUrl;
      for (final item in rawMessages.whereType<Map<String, dynamic>>()) {
        final role = item['role'];
        final content = item['content'];
        if ((role == 'user' || role == 'assistant') && content is String) {
          final sessionMatch = RegExp(
            r'\[SARA_PLAYWRIGHT_SESSION session_id=([0-9a-f-]{36}) origin=([^\]]+)\]',
          ).firstMatch(content);
          if (content.contains('[SARA_PLAYWRIGHT_SESSION_CLOSED session_id=')) {
            restoredSessionId = null;
            restoredPageUrl = null;
          }
          if (sessionMatch != null) {
            restoredSessionId = sessionMatch.group(1);
            restoredPageUrl = sessionMatch.group(2);
          }
          restored.add(_SaraChatMessage(
            text: content,
            fromSara: role == 'assistant',
            sessionId: role == 'assistant' ? sessionMatch?.group(1) : null,
            targetUrl: role == 'assistant' ? sessionMatch?.group(2) : null,
          ));
        }
      }
      if (!mounted) return;
      setState(() {
        _conversationId = id;
        _activeE2BSessionId = restoredSessionId;
        _activeE2BPageUrl = restoredPageUrl;
        _conversationTitle = (conversation['title'] as String?)?.trim().isNotEmpty == true
            ? (conversation['title'] as String).trim()
            : 'Sara';
        _messages
          ..clear()
          ..addAll(restored);
        _composer.clear();
      });
      _jumpToBottom();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _renameConversation() async {
    final id = _conversationId;
    if (id == null || _sending) {
      setState(() => _error = 'Primero abre o inicia una conversaciÃ³n para cambiar su nombre.');
      return;
    }
    final controller = TextEditingController(text: _conversationTitle == 'Sara' ? '' : _conversationTitle);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cambiar nombre del chat'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Nombre de la conversaciÃ³n'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    try {
      final result = await _request('/v1/conversations/$id', method: 'PATCH', body: {'title': title.trim()});
      final conversation = result['conversation'];
      if (conversation is! Map<String, dynamic>) throw StateError('No se pudo guardar el nombre.');
      if (mounted) setState(() => _conversationTitle = conversation['title'] as String? ?? title.trim());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.auto_awesome, color: colorScheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Sara', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      Text(
                        'Asistente de OmniStudio Â· ${_baseUri.host == 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ? 'Staging' : 'ProducciÃ³n'}',
                        style: const TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('sara-new-chat'),
                  tooltip: 'Nueva conversaciÃ³n',
                  onPressed: _sending ? null : _newConversation,
                  icon: const Icon(Icons.add_comment_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Herramientas de Sara',
                  onSelected: (value) {
                    switch (value) {
                      case 'code':
                        _open(SaraCodeScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'diagnostics':
                        _open(SaraConnectionDiagnosticsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'mcp':
                        _open(SaraMcpConnectionsScreen(uid: widget.uid, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'browser':
                        _open(SaraBrowserScreen(uid: widget.uid, baseUri: _baseUri));
                        break;
                      case 'image':
                        _open(SaraImageAnalysisScreen());
                        break;
                      case 'video':
                        _open(SaraVideoAnalysisScreen());
                        break;
                      case 'web':
                        _open(SaraWebCredentialsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'platforms':
                        _open(SaraComposioPlatformsScreen(uid: widget.uid, baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'vault':
                        _open(const SaraVaultScreen());
                        break;
                      case 'crypto':
                        _open(SaraCryptoGeneratorScreen(baseUri: _baseUri, client: widget.client, tokenProvider: widget.tokenProvider));
                        break;
                      case 'history':
                        _showHistory();
                        break;
                      case 'rename':
                        _renameConversation();
                        break;
                      case 'tasks':
                      case 'guide':
                      case 'do_it_for_me':
                        _open(Scaffold(
                          appBar: AppBar(
                            title: Text(value == 'do_it_for_me'
                                ? 'Sara Â· Hazlo por mÃ­'
                                : value == 'guide' ? 'Sara Â· GuÃ­ame' : 'Tareas autÃ³nomas'),
                          ),
                          body: SaraTasksScreen(
                            baseUri: _baseUri,
                            initialExecutionMode: value == 'do_it_for_me'
                                ? 'do_it_for_me'
                                : 'guide',
                          ),
                        ));
                        break;
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'code', child: ListTile(leading: Icon(Icons.code), title: Text('Sara Code · GitHub y GitLab'), dense: true)),
                    PopupMenuItem(value: 'diagnostics', child: ListTile(
                      leading: Icon(Icons.health_and_safety_outlined), title: Text('Diagnóstico de conexión'), dense: true)),
                    PopupMenuItem(value: 'mcp', child: ListTile(
                      leading: Icon(Icons.hub_outlined), title: Text('Conectar servidores MCP'), dense: true)),
                    PopupMenuItem(value: 'browser', child: ListTile(
                      leading: Icon(Icons.travel_explore), title: Text('Navegación web de Sara'), dense: true)),
                    PopupMenuItem(value: 'web', child: ListTile(
                      leading: Icon(Icons.vpn_key_outlined), title: Text('API web y credenciales'), dense: true)),
                    PopupMenuItem(value: 'platforms', child: ListTile(
                      leading: Icon(Icons.apps_outlined), title: Text('Plataformas · Composio'), dense: true)),
                    PopupMenuItem(value: 'vault', child: ListTile(
                      leading: Icon(Icons.lock_outline), title: Text('Bóveda segura de Sara'), dense: true)),
                    PopupMenuItem(value: 'crypto', child: ListTile(
                      leading: Icon(Icons.key), title: Text('Generador RSA y contraseñas'), dense: true)),
                    PopupMenuItem(value: 'history', child: ListTile(
                      leading: Icon(Icons.history), title: Text('Ver historial'), dense: true)),
                    PopupMenuItem(value: 'rename', child: ListTile(
                      leading: Icon(Icons.drive_file_rename_outline), title: Text('Cambiar nombre'), dense: true)),
                    PopupMenuItem(value: 'image', child: ListTile(
                      leading: Icon(Icons.image_outlined), title: Text('Analizar imagen'), dense: true)),
                    PopupMenuItem(value: 'video', child: ListTile(
                      leading: Icon(Icons.video_library_outlined), title: Text('Analizar vÃ­deo'), dense: true)),
                    PopupMenuItem(value: 'guide', child: ListTile(
                      leading: Icon(Icons.assistant_outlined), title: Text('Guiarme paso a paso'), dense: true)),
                    PopupMenuItem(value: 'do_it_for_me', child: ListTile(
                      leading: Icon(Icons.auto_awesome), title: Text('Hacerlo por mÃ­'), dense: true)),
                    PopupMenuItem(value: 'tasks', child: ListTile(
                      leading: Icon(Icons.checklist_outlined), title: Text('Tareas autÃ³nomas'), dense: true)),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _messages.isEmpty
                ? _WelcomePanel(
                    onSuggestion: (text) {
                      _composer.text = text;
                      _send();
                    },
                    onImage: _pickAndAnalyzeImage,
                    onVideo: _pickAndAnalyzeVideo,
                  )
                : ListView.builder(
                    key: const ValueKey('sara-chat-messages'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      }
                      final message = _messages[index];
                      return _MessageBubble(
                        message: message,
                        onOpenDesktop: message.sessionId == null || message.targetUrl == null
                            ? null
                            : () => _open(SaraDesktopSessionScreen(
                                  uid: widget.uid,
                                  sessionId: message.sessionId!,
                                  targetUrl: message.targetUrl!,
                                  baseUri: _baseUri,
                                  client: widget.client,
                                  tokenProvider: widget.tokenProvider,
                                )),
                        onReviewApproval: message.approvalPrompt == null
                            ? null
                            : () => _open(Scaffold(
                                  appBar: AppBar(title: const Text('Sara · Revisar autorización')),
                                  body: SaraTasksScreen(
                                    baseUri: _baseUri,
                                    initialExecutionMode: 'auto',
                                    initialPrompt: message.approvalPrompt,
                                    autoStartTask: false,
                                  ),
                                )),
                      );
                    },
                  ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      key: const ValueKey('sara-chat-attach-image'),
                      tooltip: 'Adjuntar imagen para analizar',
                      onPressed: _sending ? null : _pickAndAnalyzeImage,
                      icon: const Icon(Icons.image_outlined),
                    ),
                    IconButton(
                      key: const ValueKey('sara-chat-attach-video'),
                      tooltip: 'Adjuntar vídeo para analizar',
                      onPressed: _sending ? null : _pickAndAnalyzeVideo,
                      icon: const Icon(Icons.video_library_outlined),
                    ),
                    const Spacer(),
                    FilterChip(
                      key: const ValueKey('sara-web-search-toggle'),
                      selected: _webSearch,
                      avatar: const Icon(Icons.travel_explore, size: 17),
                      label: const Text('Buscar en web'),
                      onSelected: _sending ? null : (value) => setState(() => _webSearch = value),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('sara-chat-composer'),
                        controller: _composer,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: 'Escribe a Saraâ¦',
                          filled: true,
                          fillColor: const Color(0xFF242132),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('sara-chat-send'),
                      tooltip: 'Enviar mensaje',
                      onPressed: _sending ? null : _send,
                      icon: _sending
                          ? const SizedBox.square(dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({
    required this.onSuggestion,
    required this.onImage,
    required this.onVideo,
  });

  final ValueChanged<String> onSuggestion;
  final VoidCallback onImage;
  final VoidCallback onVideo;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: const Color(0xFF5B4BDB).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: const Icon(Icons.auto_awesome, size: 38, color: Color(0xFFB6A9FF)),
              ),
              const SizedBox(height: 18),
              const Text('Â¿En quÃ© te ayudo hoy?',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Habla con Sara, analiza contenido y consulta informaciÃ³n.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.lightbulb_outline, size: 17),
                    label: const Text('ExplÃ­came algo'),
                    onPressed: () => onSuggestion('ExplÃ­came cÃ³mo funciona la inteligencia artificial.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.code, size: 17),
                    label: const Text('AyÃºdame con cÃ³digo'),
                    onPressed: () => onSuggestion('AyÃºdame a revisar y mejorar este cÃ³digo.'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.search, size: 17),
                    label: const Text('Investiga un tema'),
                    onPressed: () => onSuggestion('Investiga las novedades de tecnologÃ­a mÃ¡s importantes.'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: onImage,
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('Imagen'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: onVideo,
                    icon: const Icon(Icons.video_library_outlined),
                    label: const Text('VÃ­deo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, this.onReviewApproval, this.onOpenDesktop});

  final _SaraChatMessage message;
  final VoidCallback? onReviewApproval;
  final VoidCallback? onOpenDesktop;

  @override
  Widget build(BuildContext context) {
    final isSara = message.fromSara;
    return Align(
      alignment: isSara ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.84,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: isSara ? const Color(0xFF242132) : const Color(0xFF5142B8),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isSara ? 5 : 18),
            bottomRight: Radius.circular(isSara ? 18 : 5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(message.text, style: const TextStyle(height: 1.4)),
            if (onOpenDesktop != null) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('sara-open-desktop-live-view'),
                onPressed: onOpenDesktop,
                icon: const Icon(Icons.desktop_windows_outlined, size: 18),
                label: const Text('Abrir Live View'),
              ),
            ],
            if (onReviewApproval != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('sara-review-approval'),
                onPressed: onReviewApproval,
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Revisar en Tareas de Sara'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

