import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/storage/local_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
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
    LocalDatabase.instance.revision.addListener(_loadBurnedCalories);
  }

  @override
  void dispose() {
    LocalDatabase.instance.revision.removeListener(_loadBurnedCalories);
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
      HapticFeedback.mediumImpact();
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
      HapticFeedback.heavyImpact();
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
    final consumedFrac =
        (_totalCaloriesConsumed / _calorieGoal).clamp(0.0, 1.0).toDouble();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Nutrition'),
        bottom: SegmentedTabs(
          controller: _tabController,
          tabs: const [
            Tab(
              height: 42,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.restaurant_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('Food'),
                ],
              ),
            ),
            Tab(
              height: 42,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.local_drink_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('Drinks'),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Energy balance summary
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: AppCard(
              highlight: true,
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  ProgressRing(
                    value: consumedFrac,
                    size: 92,
                    stroke: 9,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          child: Text(
                            '$_netCaloriesRemaining',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const Text(
                          'kcal left',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      children: [
                        _SummaryMetric(
                          icon: Icons.flag_rounded,
                          label: 'Daily goal',
                          value: '$_calorieGoal kcal',
                        ),
                        const SizedBox(height: 10),
                        _SummaryMetric(
                          icon: Icons.restaurant_rounded,
                          label: 'Eaten',
                          value: '$_totalCaloriesConsumed kcal',
                        ),
                        const SizedBox(height: 10),
                        _SummaryMetric(
                          icon: Icons.local_fire_department_rounded,
                          label: 'Burned',
                          value: '${_burnedCalories.toInt()} kcal',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Food & Drinks tab views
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
                  submitLabel: 'Log Food',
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
                  submitLabel: 'Log Drink',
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
    final filteredLogs =
        _loggedEntries.where((e) => e.itemType == itemType).toList();
    final isFood = itemType == 'food';

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
      children: [
        AppCard(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconBadge(
                      icon: isFood
                          ? Icons.restaurant_rounded
                          : Icons.local_drink_rounded,
                      size: 38,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFood ? 'Add a meal' : 'Add a drink',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'AI estimates the calories for you',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: itemController,
                  enabled: !_isSubmitting,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Item name',
                    hintText: itemHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Please enter an item name'
                      : null,
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: qtyController,
                        enabled: !_isSubmitting,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) =>
                            _submitEntry(itemType: itemType),
                        decoration: const InputDecoration(
                          labelText: 'Quantity',
                          hintText: 'e.g. 150',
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
                        dropdownColor: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(AppRadii.tile),
                        icon: const Icon(Icons.expand_more_rounded,
                            color: AppColors.textSecondary),
                        decoration: const InputDecoration(labelText: 'Unit'),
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
                const SizedBox(height: 18),
                PrimaryButton(
                  label: submitLabel,
                  leadingIcon: Icons.add_rounded,
                  isLoading: _isSubmitting,
                  onPressed: () => _submitEntry(itemType: itemType),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 26),
        SectionHeader(
          title: isFood ? 'Logged Food' : 'Logged Drinks',
          actionLabel: filteredLogs.isEmpty
              ? null
              : '${filteredLogs.fold<int>(0, (s, e) => s + e.calories)} kcal',
        ),
        if (filteredLogs.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                Icon(
                  isFood ? Icons.restaurant_rounded : Icons.local_drink_rounded,
                  color: AppColors.textMuted,
                  size: 28,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Nothing logged here yet today.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          )
        else
          ...filteredLogs.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                radius: AppRadii.tile,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    IconBadge(
                      icon: entry.itemType == 'food'
                          ? Icons.restaurant_rounded
                          : Icons.local_drink_rounded,
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.itemName,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${entry.quantity} ${entry.unit}',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${entry.calories} kcal',
                      style: const TextStyle(
                        color: AppColors.lime,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SummaryMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.lime),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
