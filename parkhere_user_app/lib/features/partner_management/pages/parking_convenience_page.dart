import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:file_picker/file_picker.dart';

import '../../../core/services/api_service.dart';
import '../../../core/services/local_storage_service.dart';
import 'convenience_pos_page.dart';

class ParkingConveniencePage extends StatefulWidget {
  final String parkingId;
  final String parkingName;
  final String serviceType;

  const ParkingConveniencePage({
    super.key,
    required this.parkingId,
    required this.parkingName,
    this.serviceType = 'parking',
  });

  @override
  State<ParkingConveniencePage> createState() => _ParkingConveniencePageState();
}

class _ParkingConveniencePageState extends State<ParkingConveniencePage> {
  final _api = ApiService();
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _categories = [];
  bool _loading = true;
  bool _menuEnabled = false;
  bool _coverChargeEnabled = false;
  bool _coverChargeRequired = false;
  bool _waiterServiceEnabled = false;
  bool _waiterServiceRequired = false;
  bool _tipsEnabled = false;
  bool _tipFoodEnabled = true;
  bool _tipServiceEnabled = true;
  double _coverCharge = 0;
  double _waiterServicePercent = 10;
  String? _waiterPixKey;

  String get _basePath => widget.serviceType == 'parking'
      ? '/partners/parking-management/${widget.parkingId}'
      : '/partners/service-convenience/${widget.serviceType}/${widget.parkingId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      final result = await _api.getAuthorized('$_basePath/conveniences', token);
      final categories = await _api.getAuthorized(
        '$_basePath/convenience-categories',
        token,
      );
      final settings = await _api.getAuthorizedMap(
        '$_basePath/convenience-menu/settings',
        token,
      );
      if (!mounted) return;
      setState(() {
        _items = result.whereType<Map<String, dynamic>>().toList();
        _categories = categories.whereType<Map<String, dynamic>>().toList();
        _menuEnabled = settings['menu_enabled'] == true;
        _coverChargeEnabled = settings['cover_charge_enabled'] == true;
        _coverChargeRequired = settings['cover_charge_required'] == true;
        _waiterServiceEnabled = settings['waiter_service_enabled'] == true;
        _waiterServiceRequired = settings['waiter_service_required'] == true;
        _tipsEnabled = settings['tips_enabled'] == true;
        _tipFoodEnabled = settings['tip_food_enabled'] != false;
        _tipServiceEnabled = settings['tip_service_enabled'] != false;
        _coverCharge = (settings['cover_charge'] as num? ?? 0).toDouble();
        _waiterServicePercent =
            (settings['waiter_service_percent'] as num? ?? 10).toDouble();
        _waiterPixKey = settings['waiter_pix_key'] as String?;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível carregar os produtos: $error'),
        ),
      );
    }
  }

  Future<void> _editMenuSettings() async {
    final cover = TextEditingController(text: _coverCharge.toStringAsFixed(2));
    final waiter = TextEditingController(
      text: _waiterServicePercent.toStringAsFixed(2),
    );
    final waiterPixKey = TextEditingController(text: _waiterPixKey ?? '');
    var menuEnabled = _menuEnabled;
    var coverEnabled = _coverChargeEnabled;
    var coverRequired = _coverChargeRequired;
    var waiterEnabled = _waiterServiceEnabled;
    var waiterRequired = _waiterServiceRequired;
    var tipsEnabled = _tipsEnabled;
    var tipFoodEnabled = _tipFoodEnabled;
    var tipServiceEnabled = _tipServiceEnabled;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Menu online da lanchonete'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Menu ativo'),
                  subtitle: const Text('Disponível pelo QR Code público'),
                  value: menuEnabled,
                  onChanged: (value) =>
                      setDialogState(() => menuEnabled = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Cobrar couvert'),
                  value: coverEnabled,
                  onChanged: (value) =>
                      setDialogState(() => coverEnabled = value),
                ),
                if (coverEnabled)
                  Column(
                    children: [
                      TextField(
                        controller: cover,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Valor do couvert',
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Obrigatório na comanda'),
                        value: coverRequired,
                        onChanged: (value) =>
                            setDialogState(() => coverRequired = value),
                      ),
                    ],
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Serviço de garçom'),
                  subtitle: const Text('Percentual opcional sobre a comanda'),
                  value: waiterEnabled,
                  onChanged: (value) =>
                      setDialogState(() => waiterEnabled = value),
                ),
                if (waiterEnabled)
                  Column(
                    children: [
                      TextField(
                        controller: waiter,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Percentual do serviço (padrão 10%)',
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Obrigatório na comanda'),
                        value: waiterRequired,
                        onChanged: (value) =>
                            setDialogState(() => waiterRequired = value),
                      ),
                      TextField(
                        controller: waiterPixKey,
                        decoration: const InputDecoration(
                          labelText: 'Chave Pix do garçom (opcional)',
                          helperText:
                              'Usada no split de gorjeta exclusiva do atendimento.',
                        ),
                      ),
                    ],
                  ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Permitir caixinha do garçom'),
                  subtitle: const Text(
                    'O cliente escolhe a gorjeta no fechamento.',
                  ),
                  value: tipsEnabled,
                  onChanged: (value) =>
                      setDialogState(() => tipsEnabled = value),
                ),
                if (tipsEnabled) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gorjeta pela comida'),
                    value: tipFoodEnabled,
                    onChanged: (value) =>
                        setDialogState(() => tipFoodEnabled = value ?? false),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gorjeta pelo atendimento'),
                    value: tipServiceEnabled,
                    onChanged: (value) => setDialogState(
                      () => tipServiceEnabled = value ?? false,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {
                'menu_enabled': menuEnabled,
                'cover_charge_enabled': coverEnabled,
                'cover_charge_required': coverRequired,
                'cover_charge':
                    double.tryParse(cover.text.replaceAll(',', '.')) ?? 0,
                'waiter_service_enabled': waiterEnabled,
                'waiter_service_required': waiterRequired,
                'waiter_service_percent':
                    double.tryParse(waiter.text.replaceAll(',', '.')) ?? 10,
                'waiter_pix_key': waiterPixKey.text.trim().isEmpty
                    ? null
                    : waiterPixKey.text.trim(),
                'tips_enabled': tipsEnabled,
                'tip_food_enabled': tipFoodEnabled,
                'tip_service_enabled': tipServiceEnabled,
              }),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    cover.dispose();
    waiter.dispose();
    waiterPixKey.dispose();
    if (result == null || !mounted) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      await _api.putAuthorized(
        '$_basePath/convenience-menu/settings',
        result,
        token,
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível atualizar o menu: $error')),
      );
    }
  }

  Future<void> _showMenuQr() async {
    if (!_menuEnabled) {
      await _editMenuSettings();
      return;
    }
    final origin = Uri.base.origin == 'null' ? '' : Uri.base.origin;
    final url = widget.serviceType == 'parking'
        ? '$origin/menu/${widget.parkingId}'
        : '$origin/service-menu/${widget.serviceType}/${widget.parkingId}';
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('QR Code do menu online'),
        // QrImageView uses LayoutBuilder internally. AlertDialog asks its
        // content for intrinsic dimensions on web, which is unsupported by
        // LayoutBuilder and caused the menu dialog to crash in CanvasKit/DDC.
        content: SizedBox(
          width: 300,
          height: 280,
          child: Column(
            children: [
              Expanded(
                child: Center(child: QrImageView(data: url, size: 220)),
              ),
              const SizedBox(height: 8),
              SelectableText(url, textAlign: TextAlign.center, maxLines: 2),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  Future<void> _add() async {
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ConvenienceDialog(categories: _categories),
    );
    if (data == null) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      if (data['category_id'] == null) {
        final category = await _api.postAuthorized(
          '$_basePath/convenience-categories',
          {'name': data['category'], 'subcategory': data['subcategory']},
          token,
        );
        data['category_id'] = category['id'];
      }
      final bytes = data['_image_bytes'] as List<int>?;
      final fileName = data['_image_file_name'] as String?;
      final payload = Map<String, dynamic>.from(data)
        ..remove('_image_bytes')
        ..remove('_image_file_name');
      final created = await _api.postAuthorized('$_basePath/conveniences', payload, token);
      if (bytes != null && fileName != null && created['id'] != null) {
        await _api.uploadAuthorizedFile(
          '$_basePath/conveniences/${created['id']}/image', token, fileName, bytes,
        );
      }
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível salvar o produto: $error')),
      );
    }
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          _ConvenienceDialog(categories: _categories, initial: item),
    );
    if (data == null) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      final updateData = Map<String, dynamic>.from(data)
        ..remove('_image_bytes')
        ..remove('_image_file_name');
      await _api.putAuthorized(
        '$_basePath/conveniences/${item['id']}',
        updateData,
        token,
      );
      final bytes = data['_image_bytes'] as List<int>?;
      final fileName = data['_image_file_name'] as String?;
      if (bytes != null && fileName != null) {
        await _api.uploadAuthorizedFile(
          '$_basePath/conveniences/${item['id']}/image', token, fileName, bytes,
        );
      }
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível atualizar o produto: $error')),
      );
    }
  }

  Future<void> _deactivate(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Desativar produto?'),
        content: Text('O produto “${item['name']}” não aparecerá mais no PDV.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Desativar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final token = (await LocalStorageService().getTokens())['access'];
      if (token == null) throw Exception('Sessão expirada.');
      await _api.deleteAuthorized(
        '$_basePath/conveniences/${item['id']}',
        token,
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível desativar o produto: $error')),
      );
    }
  }

  Widget _productImage(Map<String, dynamic> item) {
    final url = item['image_url']?.toString().trim() ?? '';
    if (url.isEmpty) {
      return const CircleAvatar(child: Icon(Icons.shopping_bag_outlined));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        url,
        width: 58,
        height: 58,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
            const CircleAvatar(child: Icon(Icons.image_not_supported_outlined)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Conveniência · ${widget.parkingName}'),
        actions: [
          IconButton(
            tooltip: 'Caixa / ponto de venda',
            icon: const Icon(Icons.point_of_sale_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ConveniencePosPage(
                  parkingId: widget.parkingId,
                  parkingName: widget.parkingName,
                  serviceType: widget.serviceType,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Configurar menu online',
            icon: Icon(
              _menuEnabled ? Icons.qr_code_2 : Icons.qr_code_2_outlined,
            ),
            onPressed: _showMenuQr,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Produto'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Card(
                  child: ListTile(
                    leading: Icon(
                      _menuEnabled ? Icons.public : Icons.public_off,
                      color: _menuEnabled ? Colors.green : Colors.grey,
                    ),
                    title: Text(
                      _menuEnabled
                          ? 'Menu online ativo'
                          : 'Menu online inativo',
                    ),
                    subtitle: Text(
                      _menuEnabled
                          ? 'A unidade pode divulgar o catálogo por QR Code.'
                          : 'Ative para disponibilizar o cardápio online.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _editMenuSettings,
                  ),
                ),
                if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: Center(child: Text('Nenhum produto cadastrado.')),
                  ),
                for (final item in _items)
                  Card(
                    child: ListTile(
                      leading: _productImage(item),
                      title: Text(item['name'] as String? ?? ''),
                      subtitle: Text(
                        '${item['category'] ?? ''}${item['subcategory'] == null ? '' : ' · ${item['subcategory']}'}\n'
                        '${item['description'] ?? ''}'
                        '${item['stock_quantity'] == null ? '' : '\nEstoque: ${item['stock_quantity']}'}',
                      ),
                      isThreeLine: true,
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          Text(
                            'R\$ ${(item['price'] as num? ?? 0).toStringAsFixed(2)}',
                          ),
                          PopupMenuButton<String>(
                            padding: EdgeInsets.zero,
                            onSelected: (value) => value == 'edit'
                                ? _edit(item)
                                : _deactivate(item),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('Editar'),
                              ),
                              PopupMenuItem(
                                value: 'deactivate',
                                child: Text('Desativar'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ConvenienceDialog extends StatefulWidget {
  final List<Map<String, dynamic>> categories;
  final Map<String, dynamic>? initial;
  const _ConvenienceDialog({required this.categories, this.initial});

  @override
  State<_ConvenienceDialog> createState() => _ConvenienceDialogState();
}

class _ConvenienceDialogState extends State<_ConvenienceDialog> {
  final category = TextEditingController();
  final subcategory = TextEditingController();
  final name = TextEditingController();
  final description = TextEditingController();
  final price = TextEditingController(text: '0');
  final barcode = TextEditingController();
  final stock = TextEditingController();
  final imageUrl = TextEditingController();
  String? categoryId;
  List<int>? imageBytes;
  String? imageFileName;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      categoryId = initial['category_id'] as String?;
      category.text = initial['category'] as String? ?? '';
      subcategory.text = initial['subcategory'] as String? ?? '';
      name.text = initial['name'] as String? ?? '';
      description.text = initial['description'] as String? ?? '';
      price.text = ((initial['price'] as num?) ?? 0).toStringAsFixed(2);
      barcode.text = initial['barcode'] as String? ?? '';
      stock.text = initial['stock_quantity']?.toString() ?? '';
      imageUrl.text = initial['image_url'] as String? ?? '';
    }
  }

  @override
  void dispose() {
    for (final controller in [
      category,
      subcategory,
      name,
      description,
      price,
      barcode,
      stock,
      imageUrl,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.initial == null
            ? 'Novo produto de conveniência'
            : 'Editar produto',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.categories.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: categoryId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Categoria existente',
                ),
                items: widget.categories.map((item) {
                  final label =
                      '${item['name']}${item['subcategory'] == null ? '' : ' · ${item['subcategory']}'}';
                  return DropdownMenuItem(
                    value: item['id'] as String,
                    child: Text(label, overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (value) => setState(() {
                  categoryId = value;
                  final selected = widget.categories.firstWhere(
                    (item) => item['id'] == value,
                    orElse: () => const <String, dynamic>{},
                  );
                  category.text = selected['name'] as String? ?? '';
                  subcategory.text = selected['subcategory'] as String? ?? '';
                }),
              ),
            _field(category, 'Categoria'),
            _field(subcategory, 'Subcategoria (opcional)'),
            _field(name, 'Nome do produto'),
            _field(description, 'Descrição (opcional)'),
            _field(imageUrl, 'URL da foto do produto (opcional)'),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final result = await FilePicker.platform.pickFiles(
                    type: FileType.image,
                    withData: true,
                  );
                  final file = result?.files.single;
                  if (file?.bytes == null) return;
                  setState(() {
                    imageBytes = file!.bytes;
                    imageFileName = file.name;
                    imageUrl.clear();
                  });
                },
                icon: const Icon(Icons.upload_file),
                label: Text(imageFileName == null ? 'Enviar foto' : imageFileName!),
              ),
            ),
            _field(price, 'Preço', keyboard: TextInputType.number),
            _field(
              barcode,
              'Código de barras (opcional)',
              keyboard: TextInputType.number,
            ),
            _field(
              stock,
              'Estoque (vazio = sem controle)',
              keyboard: TextInputType.number,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final value = double.tryParse(price.text.replaceAll(',', '.'));
            if (category.text.trim().isEmpty && categoryId == null ||
                name.text.trim().isEmpty ||
                value == null ||
                value < 0) {
              return;
            }
            final categoryName = category.text.trim().isNotEmpty
                ? category.text.trim()
                : (widget.categories.firstWhere(
                            (item) => item['id'] == categoryId,
                            orElse: () => const <String, dynamic>{},
                          )['name']
                          as String? ??
                      '');
            Navigator.pop(context, {
              'category': categoryName,
              'category_id': categoryId,
              'subcategory': subcategory.text.trim().isEmpty
                  ? null
                  : subcategory.text.trim(),
              'name': name.text.trim(),
              'description': description.text.trim().isEmpty
                  ? null
                  : description.text.trim(),
              'image_url': imageUrl.text.trim().isEmpty
                  ? null
                  : imageUrl.text.trim(),
              if (imageBytes != null) '_image_bytes': imageBytes,
              if (imageFileName != null) '_image_file_name': imageFileName,
              'price': value,
              'barcode': barcode.text.trim().isEmpty
                  ? null
                  : barcode.text.trim(),
              'stock_quantity': stock.text.trim().isEmpty
                  ? null
                  : int.tryParse(stock.text.trim()),
              'is_active': true,
            });
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}
