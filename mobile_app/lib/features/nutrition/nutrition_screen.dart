import 'package:flutter/material.dart';

import '../../core/storage/local_database.dart';
import '../../services/api_service.dart';

/// Nutrition tracker screen with separate tabs for Solids (Food) and
/// Liquids (Drinks), wired to `POST /coach/nutrition/log`.
class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  final _foodFormKey = GlobalKey<FormState>();
  final _drinkFormKey = GlobalKey<FormState>();

  final _foodItemCtrl = TextEditingController();
  final _foodQtyCtrl = TextEditingController();
  String _foodUnit = 'grams';

  final _drinkItemCtrl = TextEditingController();
  final _drinkQtyCtrl = TextEditingController();
  String _drinkUnit = 'ml';

  static const List<String> _foodUnits = [
    'grams',
    'oz',
    'servings',
    'pieces',
    'cups',
  ];
  static const List<String> _drinkUnits = [
    'ml',
    'liters',
    'fl oz',
    'cups',
    'glasses',
  ];

  final int _calorieGoal = 2200;
  double _burnedCalories = 0.0;
  bool _isSubmitting = false;
  final List<NutritionLogResult> _loggedEntries = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadBurnedCalories();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _foodItemCtrl.dispose();
    _foodQtyCtrl.dispose();
    _drinkItemCtrl.dispose();
    _drinkQtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBurnedCalories() async {
    final burned = await LocalDatabase.instance.getTotalCaloriesBurned();
    if (mounted) {
      setState(() {
        _burnedCalories = burned;
      });
    }
  }

  int get _totalCaloriesConsumed =>
      _loggedEntries.fold(0, (sum, entry) => sum + entry.calories);

  int get _netCaloriesRemaining =>
      _calorieGoal - _totalCaloriesConsumed + _burnedCalories.toInt();

  Future<void> _submitEntry({required String itemType}) async {
    final isFood = itemType == 'food';
    final formKey = isFood ? _foodFormKey : _drinkFormKey;
    if (!(formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();

    final itemCtrl = isFood ? _foodItemCtrl : _drinkItemCtrl;
    final qtyCtrl = isFood ? _foodQtyCtrl : _drinkQtyCtrl;
    final unit = isFood ? _foodUnit : _drinkUnit;

    final item = itemCtrl.text.trim();
    final quantity = double.parse(qtyCtrl.text.trim());

    setState(() => _isSubmitting = true);

    try {
      final result = await ApiService.instance.logNutrition(
        item: item,
        quantity: quantity,
        unit: unit,
        itemType: itemType,
      );

      if (!mounted) return;
      itemCtrl.clear();
      qtyCtrl.clear();
      setState(() {
        _loggedEntries.insert(0, result);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Logged ${result.itemName} (${result.calories} kcal)',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 400) {
        await _showRejectionDialog(e.message);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _showRejectionDialog(String reason) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colorScheme.surface,
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: colorScheme.error),
            const SizedBox(width: 8),
            Text(
              'Item Rejected',
              style: theme.textTheme.titleMedium?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          reason,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        title: Text(
          'Nutrition Tracker',
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: colorScheme.primary,
          labelColor: colorScheme.primary,
          unselectedLabelColor: colorScheme.onSurface.withOpacity(0.6),
          tabs: const [
            Tab(
              icon: Icon(Icons.restaurant_rounded),
              text: 'Solids (Food)',
            ),
            Tab(
              icon: Icon(Icons.local_drink_rounded),
              text: 'Liquids (Drinks)',
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Energy Balance Summary Card
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Card(
              color: colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: theme.dividerColor),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _SummaryMetric(
                      label: 'Goal',
                      value: '$_calorieGoal kcal',
                      color: colorScheme.onSurface,
                    ),
                    _SummaryMetric(
                      label: 'Logged',
                      value: '$_totalCaloriesConsumed kcal',
                      color: colorScheme.primary,
                    ),
                    _SummaryMetric(
                      label: 'Burned',
                      value: '${_burnedCalories.toInt()} kcal',
                      color: colorScheme.secondary,
                    ),
                    _SummaryMetric(
                      label: 'Remaining',
                      value: '$_netCaloriesRemaining',
                      color: colorScheme.onSurface,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Solids (Food) & Liquids (Drinks) Tab Views
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildTabBody(
                  context: context,
                  formKey: _foodFormKey,
                  itemController: _foodItemCtrl,
                  qtyController: _foodQtyCtrl,
                  itemHint: 'e.g. Grilled Chicken Breast',
                  units: _foodUnits,
                  selectedUnit: _foodUnit,
                  onUnitChanged: (val) {
                    if (val != null) setState(() => _foodUnit = val);
                  },
                  submitLabel: 'Log Solid Food',
                  itemType: 'food',
                ),
                _buildTabBody(
                  context: context,
                  formKey: _drinkFormKey,
                  itemController: _drinkItemCtrl,
                  qtyController: _drinkQtyCtrl,
                  itemHint: 'e.g. Whey Protein Shake',
                  units: _drinkUnits,
                  selectedUnit: _drinkUnit,
                  onUnitChanged: (val) {
                    if (val != null) setState(() => _drinkUnit = val);
                  },
                  submitLabel: 'Log Liquid Drink',
                  itemType: 'drink',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody({
    required BuildContext context,
    required GlobalKey<FormState> formKey,
    required TextEditingController itemController,
    required TextEditingController qtyController,
    required String itemHint,
    required List<String> units,
    required String selectedUnit,
    required ValueChanged<String?> onUnitChanged,
    required String submitLabel,
    required String itemType,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final filteredLogs =
        _loggedEntries.where((e) => e.itemType == itemType).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: itemController,
                    enabled: !_isSubmitting,
                    decoration: InputDecoration(
                      labelText: 'Item Name',
                      hintText: itemHint,
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Please enter an item name'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: qtyController,
                          enabled: !_isSubmitting,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Quantity',
                            hintText: 'e.g. 150',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) {
                            final parsed = double.tryParse(v?.trim() ?? '');
                            if (parsed == null || parsed <= 0) {
                              return 'Enter > 0';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selectedUnit,
                          decoration: const InputDecoration(
                            labelText: 'Unit',
                            border: OutlineInputBorder(),
                          ),
                          items: units
                              .map(
                                (u) => DropdownMenuItem(
                                  value: u,
                                  child: Text(u),
                                ),
                              )
                              .toList(),
                          onChanged: _isSubmitting ? null : onUnitChanged,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed:
                        _isSubmitting ? null : () => _submitEntry(itemType: itemType),
                    child: _isSubmitting
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : Text(submitLabel),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          itemType == 'food' ? 'Logged Solids' : 'Logged Liquids',
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        if (filteredLogs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No items logged in this section yet.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurface.withOpacity(0.55),
              ),
            ),
          )
        else
          ...filteredLogs.map(
            (entry) => Card(
              color: colorScheme.surface,
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: theme.dividerColor),
              ),
              child: ListTile(
                leading: Icon(
                  entry.itemType == 'food'
                      ? Icons.restaurant_rounded
                      : Icons.local_drink_rounded,
                  color: colorScheme.primary,
                ),
                title: Text(
                  entry.itemName,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                subtitle: Text(
                  '${entry.quantity} ${entry.unit}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface.withOpacity(0.65),
                  ),
                ),
                trailing: Text(
                  '${entry.calories} kcal',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.secondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6),
          ),
        ),
      ],
    );
  }
}
