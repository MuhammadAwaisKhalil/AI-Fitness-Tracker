import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/storage/local_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../services/api_service.dart';

/// Nutrition tracker screen with Food, Drinks, and personalized Plan tabs,
/// wired to `/coach/nutrition/log` and `/coach/nutrition/plan`.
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
  final _planFormKey = GlobalKey<FormState>();

  final _foodItemCtrl = TextEditingController();
  final _foodQtyCtrl = TextEditingController();
  String _foodUnit = 'grams';

  final _drinkItemCtrl = TextEditingController();
  final _drinkQtyCtrl = TextEditingController();
  String _drinkUnit = 'ml';

  final _ageCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _dietPrefCtrl = TextEditingController();
  String? _selectedSex;
  String? _selectedActivityLevel;
  String _selectedGoal = 'maintain';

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
  static const Map<String, String> _sexOptions = {
    'male': 'Male',
    'female': 'Female',
  };
  static const Map<String, String> _activityOptions = {
    'sedentary': 'Sedentary (desk job)',
    'light': 'Light (1-3 days/wk)',
    'moderate': 'Moderate (3-5 days/wk)',
    'active': 'Active (6-7 days/wk)',
    'very_active': 'Very active (intense/physical)',
  };
  static const Map<String, String> _goalOptions = {
    'lose': 'Lose weight',
    'maintain': 'Maintain weight',
    'gain': 'Gain weight',
  };

  static const int _fallbackCalorieGoal = 2200;
  double _burnedCalories = 0.0;
  bool _isSubmitting = false;
  final List<NutritionLogResult> _loggedEntries = [];

  NutritionPlanResult? _plan;
  bool _isLoadingPlan = true;
  String? _planLoadError;
  bool _isEditingPlan = false;
  bool _isGeneratingPlan = false;

  int get _calorieGoal => _plan?.calorieTarget ?? _fallbackCalorieGoal;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadBurnedCalories();
    _loadNutritionPlan();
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
    _ageCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _dietPrefCtrl.dispose();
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

  void _prefillPlanForm(NutritionPlanResult plan) {
    _ageCtrl.text = '${plan.age}';
    _weightCtrl.text = plan.weightKg % 1 == 0
        ? plan.weightKg.toInt().toString()
        : plan.weightKg.toString();
    _heightCtrl.text = plan.heightCm % 1 == 0
        ? plan.heightCm.toInt().toString()
        : plan.heightCm.toString();
    _dietPrefCtrl.text = plan.dietPreference ?? '';
    _selectedSex = _sexOptions.containsKey(plan.sex) ? plan.sex : null;
    _selectedActivityLevel =
        _activityOptions.containsKey(plan.activityLevel)
            ? plan.activityLevel
            : null;
    _selectedGoal =
        _goalOptions.containsKey(plan.goal) ? plan.goal : 'maintain';
  }

  Future<void> _loadNutritionPlan() async {
    setState(() {
      _isLoadingPlan = true;
      _planLoadError = null;
    });

    try {
      final plan = await ApiService.instance.fetchNutritionPlan();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _isLoadingPlan = false;
        _planLoadError = null;
        if (plan != null) {
          _prefillPlanForm(plan);
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingPlan = false;
        _planLoadError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPlan = false;
        _planLoadError = 'Could not load your nutrition plan.';
      });
    }
  }

  Future<void> _submitPlan() async {
    if (!(_planFormKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();

    final age = int.parse(_ageCtrl.text.trim());
    final weightKg = double.parse(_weightCtrl.text.trim());
    final heightCm = double.parse(_heightCtrl.text.trim());
    final dietPref = _dietPrefCtrl.text.trim();

    setState(() => _isGeneratingPlan = true);

    try {
      final plan = await ApiService.instance.generateNutritionPlan(
        age: age,
        sex: _selectedSex,
        weightKg: weightKg,
        heightCm: heightCm,
        activityLevel: _selectedActivityLevel,
        goal: _selectedGoal,
        dietPreference: dietPref.isEmpty ? null : dietPref,
      );

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _plan = plan;
        _isEditingPlan = false;
        _planLoadError = null;
        _prefillPlanForm(plan);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Daily nutrition plan ready (${plan.calorieTarget} kcal/day)',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _isGeneratingPlan = false);
      }
    }
  }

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
            Tab(
              height: 42,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('Plan'),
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
                _buildPlanTabBody(context),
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

  Widget _buildPlanTabBody(BuildContext context) {
    if (_isLoadingPlan && _plan == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
        children: const [
          AppCard(
            padding: EdgeInsets.all(24),
            child: Column(
              children: [
                CircularProgressIndicator(color: AppColors.lime),
                SizedBox(height: 14),
                Text(
                  'Loading your nutrition plan...',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_planLoadError != null && _plan == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
        children: [
          AppCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.danger,
                  size: 32,
                ),
                const SizedBox(height: 10),
                Text(
                  _planLoadError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: 'Retry',
                  leadingIcon: Icons.refresh_rounded,
                  onPressed: _loadNutritionPlan,
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_plan != null && !_isEditingPlan) {
      return _buildPlanSummary(_plan!);
    }

    return _buildPlanForm();
  }

  Widget _buildPlanSummary(NutritionPlanResult plan) {
    final activityLabel = _activityOptions[plan.activityLevel] ?? plan.activityLevel;
    final goalLabel = _goalOptions[plan.goal] ?? plan.goal;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
      children: [
        AppCard(
          highlight: true,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconBadge(
                    icon: Icons.track_changes_rounded,
                    size: 42,
                    filled: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Daily Nutrition Target',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${plan.calorieTarget} kcal / day',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppPill(label: goalLabel, icon: Icons.flag_rounded),
                  AppPill(label: activityLabel, icon: Icons.directions_run_rounded),
                  if (plan.dietPreference != null &&
                      plan.dietPreference!.trim().isNotEmpty)
                    AppPill(
                      label: plan.dietPreference!,
                      icon: Icons.restaurant_menu_rounded,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      icon: Icons.favorite_rounded,
                      label: 'BMR',
                      value: '${plan.bmr}',
                      unit: 'kcal',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      icon: Icons.bolt_rounded,
                      label: 'TDEE',
                      value: '${plan.tdee}',
                      unit: 'kcal',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: StatTile(
                icon: Icons.fitness_center_rounded,
                label: 'Protein',
                value: '${plan.proteinG}',
                unit: 'g',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                icon: Icons.grain_rounded,
                label: 'Carbs',
                value: '${plan.carbsG}',
                unit: 'g',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                icon: Icons.water_drop_rounded,
                label: 'Fat',
                value: '${plan.fatG}',
                unit: 'g',
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        SectionHeader(
          title: 'Suggested Meals',
          actionLabel: '${plan.meals.length} meals',
        ),
        ...plan.meals.map(
          (meal) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              radius: AppRadii.tile,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const IconBadge(
                        icon: Icons.restaurant_menu_rounded,
                        size: 36,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          meal.mealName,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      AppPill(label: '${meal.calories} kcal'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    meal.description,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Protein ${meal.proteinG}g · Carbs ${meal.carbsG}g · Fat ${meal.fatG}g',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        AppCard(
          radius: AppRadii.tile,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  plan.disclaimer,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          label: 'Update plan',
          leadingIcon: Icons.edit_rounded,
          onPressed: () {
            setState(() {
              _prefillPlanForm(plan);
              _isEditingPlan = true;
            });
          },
        ),
      ],
    );
  }

  Widget _buildPlanForm() {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
      children: [
        AppCard(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _planFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const IconBadge(
                      icon: Icons.auto_awesome_rounded,
                      size: 38,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _plan == null
                                ? 'Build daily nutrition plan'
                                : 'Update nutrition plan',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'Adults 18+ · Targets and AI meal ideas',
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _ageCtrl,
                        enabled: !_isGeneratingPlan,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Age',
                          hintText: '18-100',
                        ),
                        validator: (v) {
                          final age = int.tryParse(v?.trim() ?? '');
                          if (age == null || age < 18 || age > 100) {
                            return 'Adults 18-100';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedSex,
                        isExpanded: true,
                        dropdownColor: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(AppRadii.tile),
                        icon: const Icon(
                          Icons.expand_more_rounded,
                          color: AppColors.textSecondary,
                        ),
                        decoration: const InputDecoration(labelText: 'Sex'),
                        items: _sexOptions.entries
                            .map(
                              (e) => DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                            )
                            .toList(),
                        onChanged: _isGeneratingPlan
                            ? null
                            : (val) => setState(() => _selectedSex = val),
                        validator: (v) => v == null ? 'Select sex' : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _weightCtrl,
                        enabled: !_isGeneratingPlan,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Weight (kg)',
                          hintText: '30-300',
                        ),
                        validator: (v) {
                          final w = double.tryParse(v?.trim() ?? '');
                          if (w == null || w < 30 || w > 300) {
                            return '30-300 kg';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _heightCtrl,
                        enabled: !_isGeneratingPlan,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Height (cm)',
                          hintText: '120-230',
                        ),
                        validator: (v) {
                          final h = double.tryParse(v?.trim() ?? '');
                          if (h == null || h < 120 || h > 230) {
                            return '120-230 cm';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _selectedActivityLevel,
                  isExpanded: true,
                  dropdownColor: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                  icon: const Icon(
                    Icons.expand_more_rounded,
                    color: AppColors.textSecondary,
                  ),
                  decoration:
                      const InputDecoration(labelText: 'Activity level'),
                  items: _activityOptions.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: _isGeneratingPlan
                      ? null
                      : (val) => setState(() => _selectedActivityLevel = val),
                  validator: (v) =>
                      v == null ? 'Select an activity level' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _selectedGoal,
                  isExpanded: true,
                  dropdownColor: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                  icon: const Icon(
                    Icons.expand_more_rounded,
                    color: AppColors.textSecondary,
                  ),
                  decoration: const InputDecoration(labelText: 'Goal'),
                  items: _goalOptions.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: _isGeneratingPlan
                      ? null
                      : (val) {
                          if (val != null) setState(() => _selectedGoal = val);
                        },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dietPrefCtrl,
                  enabled: !_isGeneratingPlan,
                  maxLength: 100,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Diet preference (optional)',
                    hintText: 'e.g. Vegetarian, halal, no dairy',
                  ),
                ),
                const SizedBox(height: 14),
                PrimaryButton(
                  label:
                      _plan == null ? 'Generate Plan' : 'Update Plan',
                  leadingIcon: Icons.auto_awesome_rounded,
                  isLoading: _isGeneratingPlan,
                  onPressed: _submitPlan,
                ),
                if (_plan != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _isGeneratingPlan
                        ? null
                        : () => setState(() => _isEditingPlan = false),
                    child: const Text('Cancel'),
                  ),
                ],
              ],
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
