import 'package:material_ui/material_ui.dart';

import '../../api/thingspeak_api.dart';
import '../api_error_message.dart';
import '../../l10n/app_localizations.dart';
import '../../models/channel.dart';
import '../../models/channel_settings.dart';
import '../../widgets/content_width.dart';

const _defaultServerUrl = 'https://api.thingspeak.com';

// Validation messages are cut off after one line by default, which large text sizes hit.
const _errorMaxLines = 6;

class ChannelAddScreen extends StatefulWidget {
  final ThingSpeakApi api;
  final List<Channel> existingChannels;
  final Channel? initialChannel;

  const ChannelAddScreen({
    super.key,
    required this.api,
    this.existingChannels = const [],
    this.initialChannel,
  });

  @override
  State<ChannelAddScreen> createState() => _ChannelAddScreenState();
}

class _ChannelAddScreenState extends State<ChannelAddScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _serverUrlController;
  late final TextEditingController _channelIdController;
  late final TextEditingController _apiKeyController;

  late bool _isPublic;
  bool _isSaving = false;
  bool _showApiKey = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialChannel;
    _serverUrlController = TextEditingController(
      text: initial?.serverUrl ?? _defaultServerUrl,
    );
    _channelIdController = TextEditingController(
      text: initial != null ? initial.id.toString() : '',
    );
    _apiKeyController = TextEditingController(text: initial?.apiKey ?? '');
    _isPublic = initial?.isPublic ?? true;
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    _channelIdController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.initialChannel == null
              ? l10n.addChannelTitle
              : l10n.editChannelTitle,
        ),
      ),
      // The iOS number pad has no Done key, so tapping or dragging the form is the only way to close it.
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: ContentWidth(
          child: Form(
            key: _formKey,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              // Explicit padding suppresses ListView's automatic nav-bar
              // inset, so it's added back here to keep Save clear of it.
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                TextFormField(
                  controller: _serverUrlController,
                  onChanged: (_) => _apiKeyController.clear(),
                  decoration: InputDecoration(
                    labelText: l10n.fieldServerUrl,
                    errorMaxLines: _errorMaxLines,
                  ),
                  keyboardType: TextInputType.url,
                  validator: (v) => _validateServerUrl(v, l10n),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _channelIdController,
                  decoration: InputDecoration(
                    labelText: l10n.fieldChannelId,
                    errorMaxLines: _errorMaxLines,
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) => _validateChannelId(v, l10n),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text(l10n.fieldPublic)),
                    ButtonSegment(value: false, label: Text(l10n.fieldPrivate)),
                  ],
                  selected: {_isPublic},
                  onSelectionChanged: (s) => setState(() {
                    _isPublic = s.first;
                  }),
                ),
                if (!_isPublic) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _apiKeyController,
                    obscureText: !_showApiKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: l10n.fieldApiKey,
                      helperText: l10n.fieldApiKeyHelper,
                      helperMaxLines: 2,
                      errorMaxLines: _errorMaxLines,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _showApiKey ? Icons.visibility_off : Icons.visibility,
                        ),
                        tooltip: _showApiKey
                            ? l10n.hideApiKeyTooltip
                            : l10n.showApiKeyTooltip,
                        onPressed: () =>
                            setState(() => _showApiKey = !_showApiKey),
                      ),
                    ),
                    validator: (v) => _validateApiKey(v, l10n),
                  ),
                ],
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _isSaving ? null : _submit,
                  child: _isSaving
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: l10n.labelSaving,
                          ),
                        )
                      : Text(l10n.labelSave),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _validateServerUrl(String? value, AppLocalizations l10n) {
    if (value == null || value.isEmpty) return l10n.errorServerUrl;
    if (ThingSpeakApi.parseServerUrl(value.trim()) == null) {
      return l10n.errorServerUrlValid;
    }
    return null;
  }

  String? _validateChannelId(String? value, AppLocalizations l10n) {
    if (value == null || value.isEmpty) return l10n.errorChannelId;
    if (int.tryParse(value) == null) return l10n.errorChannelIdValid;
    return null;
  }

  String? _validateApiKey(String? value, AppLocalizations l10n) {
    if (!_isPublic && (value == null || value.isEmpty)) {
      return l10n.errorApiKey;
    }
    return null;
  }

  Future<void> _submit() async {
    setState(() => _errorMessage = null);
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    final channel = Channel(
      id: int.parse(_channelIdController.text.trim()),
      serverUrl: _serverUrlController.text.trim(),
      isPublic: _isPublic,
      apiKey: _isPublic ? null : _apiKeyController.text.trim(),
      settings: widget.initialChannel?.settings ?? ChannelSettings.defaults,
    );

    try {
      final enriched = await widget.api.readChannel(channel);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final isDuplicate = widget.existingChannels.any(
        (c) => c == enriched && c != widget.initialChannel,
      );
      if (isDuplicate) {
        setState(() {
          _isSaving = false;
          _errorMessage = l10n.errorDuplicateChannel;
        });
        return;
      }
      Navigator.pop(context, enriched);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = apiErrorMessage(
          context,
          channel,
          e.code,
          serverMessage: e.serverMessage,
        );
      });
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isSaving = false;
        _errorMessage = l10n.errorGeneral;
      });
    }
  }
}
