import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/storage/local_database.dart';
import '../../core/storage/plan_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../services/api_service.dart';
import '../auth/services/auth_service.dart';

/// Nutrition tracker screen with Food, Drinks, and Daily Nutrition Plan tabs,
/// wired to `/coach/nutrition/log` and `/coach/nutrition/plan`.
class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final ScrollController _planScrollCtrl = ScrollController();
  final GlobalKey _savedNutritionPlanKey = GlobalKey();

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
  String _selectedSex = 'male';
  String _selectedActivityLevel = 'moderate';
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

  static const List<String> _sexKeys = ['male', 'female'];
  static const Map<String, String> _sexLabels = {
    'male': 'Male',
    'female': 'Female',
  };
  static const Map<String, IconData> _sexIcons = {
    'male': Icons.male_rounded,
    'female': Icons.female_rounded,
  };

  static const List<String> _goalKeys = ['lose', 'maintain', 'gain'];
  static const Map<String, String> _goalLabels = {
    'lose': 'Lose',
    'maintain': 'Maintain',
    'gain': 'Gain',
  };
  static const Map<String, String> _goalLongLabels = {
    'lose': 'Lose weight',
    'maintain': 'Maintain weight',
    'gain': 'Gain weight',
  };
  static const Map<String, IconData> _goalIcons = {
    'lose': Icons.trending_down_rounded,
    'maintain': Icons.balance_rounded,
    'gain': Icons.trending_up_rounded,
  };

  static const List<String> _activityKeys = [
    'sedentary',
    'light',
    'moderate',
    'active',
    'very_active',
  ];
  static const Map<String, String> _activityLabels = {
    'sedentary': 'Sedentary',
    'light': 'Light',
    'moderate': 'Moderate',
    'active': 'Active',
    'very_active': 'Very active',
  };
  static const Map<String, String> _activityHints = {
    'sedentary': 'Little or no exercise · Desk job',
    'light': 'Light exercise · 1-3 days/week',
    'moderate': 'Moderate training · 3-5 days/week',
    'active': 'Hard exercise · 6-7 days/week',
    'very_active': 'Daily intense training or physical job',
  };

  double _burnedCalories = 0.0;
  bool _isSubmitting = false;
  bool _isLoadingLogs = false;
  final List<NutritionLogResult> _loggedEntries = [];
  final Set<int> _deletingLogIds = {};

  NutritionPlanResult? _plan;
  List<NutritionPlanResult> _allPlans = [];
  int? _lastActiveWorkoutId;
  bool _isLoadingPlan = false;
  String? _planLoadError;
  bool _isGeneratingPlan = false;
  bool _isDeletingPlan = false;
  bool _planExpanded = true;

  int? get _calorieGoal => _plan?.calorieTarget;
  WorkoutScheduleResult? get _activeWorkoutPlan => PlanStore.instance.activePlan;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _lastActiveWorkoutId = PlanStore.instance.activePlan?.id;
    _loadBurnedCalories();
    if (AuthService.instance.isLoggedIn) {
      _loadNutritionLogs();
      _loadNutritionPlan();
    }
    LocalDatabase.instance.revision.addListener(_loadBurnedCalories);
    PlanStore.instance.revision.addListener(_onPlanStoreChanged);
  }

  @override
  void dispose() {
    LocalDatabase.instance.revision.removeListener(_loadBurnedCalories);
    PlanStore.instance.revision.removeListener(_onPlanStoreChanged);
    _tabController.dispose();
    _planScrollCtrl.dispose();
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

  void _onPlanStoreChanged() {
    if (!mounted || !AuthService.instance.isLoggedIn) return;
    final activeId = PlanStore.instance.activePlan?.id;
    if (activeId != _lastActiveWorkoutId) {
      _lastActiveWorkoutId = activeId;
      _loadNutritionPlan();
    }
  }

  Future<void> _loadBurnedCalories() async {
    final burned =
        await LocalDatabase.instance.getCaloriesBurnedForDate(DateTime.now());
    if (mounted) {
      setState(() {
        _burnedCalories = burned;
      });
    }
  }

  Future<void> _loadNutritionLogs() async {
    if (_isLoadingLogs) return;
    setState(() => _isLoadingLogs = true);
    try {
      final logs = await ApiService.instance.fetchNutritionLogs();
      if (!mounted) return;
      setState(() {
        _loggedEntries
          ..clear()
          ..addAll(logs);
      });
    } on ApiException {
      // Keep screen usable when offline.
    } catch (_) {
      // Ignore transient errors.
    } finally {
      if (mounted) setState(() => _isLoadingLogs = false);
    }
  }

  Future<void> _deleteNutritionLog(NutritionLogResult entry) async {
    if (_deletingLogIds.contains(entry.id)) return;
    HapticFeedback.selectionClick();
    setState(() => _deletingLogIds.add(entry.id));
    try {
      await ApiService.instance.deleteNutritionLog(entry.id);
      if (!mounted) return;
      setState(() {
        _loggedEntries.removeWhere((e) => e.id == entry.id);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _deletingLogIds.remove(entry.id));
    }
  }

  int get _totalCaloriesConsumed =>
      _loggedEntries.fold(0, (sum, entry) => sum + entry.calories);

  int? get _netCaloriesRemaining {
    final goal = _calorieGoal;
    if (goal == null) return null;
    return goal - _totalCaloriesConsumed + _burnedCalories.toInt();
  }

  void _prefillPlanForm(NutritionPlanResult plan) {
    _ageCtrl.text = '${plan.age}';
    _weightCtrl.text = plan.weightKg % 1 == 0
        ? plan.weightKg.toInt().toString()
        : plan.weightKg.toString();
    _heightCtrl.text = plan.heightCm % 1 == 0
        ? plan.heightCm.toInt().toString()
        : plan.heightCm.toString();
    _dietPrefCtrl.text = plan.dietPreference ?? '';
    if (_sexLabels.containsKey(plan.sex)) {
      _selectedSex = plan.sex;
    }
    if (_activityLabels.containsKey(plan.activityLevel)) {
      _selectedActivityLevel = plan.activityLevel;
    }
    if (_goalLabels.containsKey(plan.goal)) {
      _selectedGoal = plan.goal;
    }
  }

  Future<void> _loadNutritionPlan() async {
    final activeWorkoutId = PlanStore.instance.activePlan?.id;
    _lastActiveWorkoutId = activeWorkoutId;
    setState(() {
      _isLoadingPlan = true;
      _planLoadError = null;
    });

    try {
      final results = await Future.wait([
        ApiService.instance.fetchNutritionPlan(
          workoutScheduleId: activeWorkoutId,
        ),
        ApiService.instance.fetchAllNutritionPlans().catchError(
              (_) => <NutritionPlanResult>[],
            ),
      ]);
      final plan = results[0] as NutritionPlanResult?;
      final allPlans = results[1] as List<NutritionPlanResult>;
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _allPlans = allPlans;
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

    final activeWorkout = _activeWorkoutPlan;
    final workoutId = activeWorkout?.id;
    final hasPlanForCurrentWorkout =
        _plan != null && _plan!.workoutScheduleId == workoutId;

    if (hasPlanForCurrentWorkout) {
      HapticFeedback.heavyImpact();
      final label = activeWorkout == null
          ? 'standalone nutrition plan'
          : 'nutrition plan for "${activeWorkout.displayTitle}"';
      final shouldReplace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace nutrition plan?'),
          content: Text(
            'You already have a saved $label. Replace it with this new one?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: AppColors.lime),
              child: const Text('Replace Plan'),
            ),
          ],
        ),
      );
      if (shouldReplace != true || !mounted) return;
    }

    final age = int.parse(_ageCtrl.text.trim());
    final weightKg = double.parse(_weightCtrl.text.trim());
    final heightCm = double.parse(_heightCtrl.text.trim());
    final dietPref = _dietPrefCtrl.text.trim();

    setState(() => _isGeneratingPlan = true);

    try {
      if (hasPlanForCurrentWorkout) {
        await ApiService.instance
            .deleteNutritionPlan(workoutScheduleId: workoutId);
      }
      final plan = await ApiService.instance.generateNutritionPlan(
        age: age,
        sex: _selectedSex,
        weightKg: weightKg,
        heightCm: heightCm,
        activityLevel: _selectedActivityLevel,
        goal: _selectedGoal,
        dietPreference: dietPref.isEmpty ? null : dietPref,
        workoutScheduleId: workoutId,
      );
      final allPlans = await ApiService.instance
          .fetchAllNutritionPlans()
          .catchError((_) => <NutritionPlanResult>[plan]);

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _plan = plan;
        _allPlans = allPlans;
        _planExpanded = true;
        _planLoadError = null;
        _prefillPlanForm(plan);
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _savedNutritionPlanKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
          );
        }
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

  Future<void> _deleteNutritionPlan() async {
    if (_plan == null || _isDeletingPlan) return;
    HapticFeedback.selectionClick();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete nutrition plan?'),
        content: const Text(
          'Remove this saved daily nutrition plan so you can generate a new one?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _isDeletingPlan = true);
    final deletedWorkoutId = _plan!.workoutScheduleId;
    try {
      await ApiService.instance
          .deleteNutritionPlan(workoutScheduleId: deletedWorkoutId);
      final allPlans = await ApiService.instance
          .fetchAllNutritionPlans()
          .catchError((_) => <NutritionPlanResult>[]);
      if (!mounted) return;
      setState(() {
        _plan = null;
        _allPlans = allPlans;
        _planLoadError = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nutrition plan deleted')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _isDeletingPlan = false);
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
    final goal = _calorieGoal;
    final remaining = _netCaloriesRemaining;
    final consumedFrac = goal == null || goal <= 0
        ? 0.0
        : (_totalCaloriesConsumed / goal).clamp(0.0, 1.0).toDouble();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Nutrition'),
        bottom: SegmentedTabs(
          controller: _tabController,
          tabs: const [
            Tab(
              height: 42,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.restaurant_rounded, size: 17),
                    SizedBox(width: 6),
                    Text('Food'),
                  ],
                ),
              ),
            ),
            Tab(
              height: 42,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.local_drink_rounded, size: 17),
                    SizedBox(width: 6),
                    Text('Drinks'),
                  ],
                ),
              ),
            ),
            Tab(
              height: 42,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 17),
                    SizedBox(width: 6),
                    Text('Plan'),
                  ],
                ),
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
                            remaining == null ? '—' : '$remaining',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Text(
                          remaining == null ? 'no plan' : 'kcal left',
                          style: const TextStyle(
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
                        GestureDetector(
                          onTap: goal == null
                              ? () => _tabController.animateTo(2)
                              : null,
                          child: _SummaryMetric(
                            icon: Icons.flag_rounded,
                            label: 'Daily goal',
                            value: goal == null
                                ? 'Create nutrition plan'
                                : '$goal kcal',
                            highlightValue: goal == null,
                          ),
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
                          label: 'Burned today',
                          value: '${_burnedCalories.toInt()} kcal',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Food, Drinks, and Plan views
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
                        key: ValueKey('$itemType-$selectedUnit'),
                        initialValue: selectedUnit,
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
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: _deletingLogIds.contains(entry.id)
                          ? null
                          : () => _deleteNutritionLog(entry),
                      tooltip: 'Delete entry',
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      color: AppColors.textMuted,
                      visualDensity: VisualDensity.compact,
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
    final savedCount = _plan == null ? 0 : 1;
    final linkedPlansCount =
        _allPlans.where((p) => p.workoutScheduleId != null).length;
    final badgeCount = linkedPlansCount > 0 ? linkedPlansCount : _allPlans.length;
    final activeWorkout = _activeWorkoutPlan;

    return ListView(
      controller: _planScrollCtrl,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 80),
      children: [
        Text(
          activeWorkout != null
              ? 'Tailored to your active workout plan: ${activeWorkout.displayTitle} (1 nutrition plan per workout plan, up to 5).'
              : 'Set your daily calorie and macro targets with AI-suggested meals. Create a workout plan to tailor nutrition to it.',
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _planFormKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _PlanFieldLabel('Goal'),
                _NutritionOptionRow(
                  keys: _goalKeys,
                  labels: _goalLabels,
                  icons: _goalIcons,
                  selected: _selectedGoal,
                  enabled: !_isGeneratingPlan,
                  onSelected: (v) => setState(() => _selectedGoal = v),
                ),
                const SizedBox(height: 16),
                const _PlanFieldLabel('Sex'),
                _NutritionOptionRow(
                  keys: _sexKeys,
                  labels: _sexLabels,
                  icons: _sexIcons,
                  selected: _selectedSex,
                  enabled: !_isGeneratingPlan,
                  onSelected: (v) => setState(() => _selectedSex = v),
                ),
                const SizedBox(height: 16),
                const _PlanFieldLabel('Activity level'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _activityKeys.map((key) {
                    final selected = key == _selectedActivityLevel;
                    return GestureDetector(
                      onTap: _isGeneratingPlan
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedActivityLevel = key);
                            },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.lime
                              : AppColors.surfaceHigh,
                          borderRadius: BorderRadius.circular(AppRadii.tile),
                          border: Border.all(
                            color:
                                selected ? AppColors.lime : AppColors.border,
                          ),
                        ),
                        child: Text(
                          _activityLabels[key]!,
                          style: TextStyle(
                            color: selected
                                ? AppColors.onLime
                                : AppColors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                Text(
                  _activityHints[_selectedActivityLevel] ?? '',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11.5,
                  ),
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
                            return '18-100';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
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
                            return '30-300';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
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
                            return '120-230';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dietPrefCtrl,
                  enabled: !_isGeneratingPlan,
                  maxLength: 100,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Diet preference (optional)',
                    hintText: 'e.g. Vegetarian, halal, high protein',
                    prefixIcon: Icon(Icons.restaurant_menu_outlined, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: _isGeneratingPlan
                      ? 'Building your plan...'
                      : 'Generate Nutrition Plan',
                  leadingIcon: Icons.auto_awesome_rounded,
                  isLoading: _isGeneratingPlan,
                  onPressed: _submitPlan,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Column(
          key: _savedNutritionPlanKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Saved Plan ($savedCount)',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                AppPill(
                  label: '$badgeCount/5 used',
                  color: badgeCount >= 5
                      ? AppColors.warning
                      : AppColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isLoadingPlan && _plan == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_planLoadError != null && _plan == null)
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.danger,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _planLoadError!,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _loadNutritionPlan,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (_plan == null)
              AppCard(
                padding: const EdgeInsets.all(18),
                child: Text(
                  activeWorkout != null
                      ? 'No nutrition plan linked to "${activeWorkout.displayTitle}" yet. Build it above!'
                      : 'No saved nutrition plan yet. Build your daily plan above!',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              )
            else
              _SavedNutritionPlanCard(
                plan: _plan!,
                goalLabel: _goalLongLabels[_plan!.goal] ?? _plan!.goal,
                activityLabel: _activityLabels[_plan!.activityLevel] ??
                    _plan!.activityLevel,
                expanded: _planExpanded,
                isBusy: _isDeletingPlan || _isGeneratingPlan,
                onToggleExpand: () {
                  HapticFeedback.selectionClick();
                  setState(() => _planExpanded = !_planExpanded);
                },
                onDelete: _deleteNutritionPlan,
              ),
            if (_allPlans.any((p) => p.id != _plan?.id)) ...[
              const SizedBox(height: 18),
              const Text(
                'Other Workout Nutrition Plans',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              for (final other in _allPlans.where((p) => p.id != _plan?.id))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        const IconBadge(
                          icon: Icons.restaurant_menu_rounded,
                          size: 36,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                other.workoutPlanTitle ?? 'Standalone plan',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${other.calorieTarget} kcal · P ${other.proteinG}g · C ${other.carbsG}g · F ${other.fatG}g',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

class _PlanFieldLabel extends StatelessWidget {
  final String text;
  const _PlanFieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Equal-width icon + label selector pills matching ScheduleScreen._OptionRow.
class _NutritionOptionRow extends StatelessWidget {
  final List<String> keys;
  final Map<String, String> labels;
  final Map<String, IconData> icons;
  final String selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  const _NutritionOptionRow({
    required this.keys,
    required this.labels,
    required this.icons,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < keys.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onSelected(keys[i]);
                    }
                  : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  color: keys[i] == selected
                      ? AppColors.lime
                      : AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                  border: Border.all(
                    color: keys[i] == selected
                        ? AppColors.lime
                        : AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      icons[keys[i]],
                      size: 19,
                      color: keys[i] == selected
                          ? AppColors.onLime
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      child: Text(
                        labels[keys[i]]!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: keys[i] == selected
                              ? AppColors.onLime
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SavedNutritionPlanCard extends StatelessWidget {
  final NutritionPlanResult plan;
  final String goalLabel;
  final String activityLabel;
  final bool expanded;
  final bool isBusy;
  final VoidCallback onToggleExpand;
  final VoidCallback onDelete;

  const _SavedNutritionPlanCard({
    required this.plan,
    required this.goalLabel,
    required this.activityLabel,
    required this.expanded,
    required this.isBusy,
    required this.onToggleExpand,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      highlight: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'ACTIVE',
                  style: TextStyle(
                    color: AppColors.onLime,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$goalLabel  ·  $activityLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: isBusy ? null : onDelete,
                tooltip: 'Delete nutrition plan',
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: AppColors.danger,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                onPressed: onToggleExpand,
                tooltip: expanded ? 'Collapse plan' : 'Expand plan',
                icon: Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                ),
                color: AppColors.textSecondary,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: onToggleExpand,
            borderRadius: BorderRadius.circular(AppRadii.small),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${plan.calorieTarget} kcal / day',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'BMR ${plan.bmr}  ·  TDEE ${plan.tdee}  ·  ${plan.meals.length} meal${plan.meals.length == 1 ? '' : 's'}'
                  '${plan.workoutPlanTitle != null && plan.workoutPlanTitle!.trim().isNotEmpty ? '  ·  ${plan.workoutPlanTitle!.trim()}' : ''}'
                  '${plan.dietPreference != null && plan.dietPreference!.trim().isNotEmpty ? '  ·  ${plan.dietPreference!.trim()}' : ''}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: 14),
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
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    icon: Icons.grain_rounded,
                    label: 'Carbs',
                    value: '${plan.carbsG}',
                    unit: 'g',
                  ),
                ),
                const SizedBox(width: 8),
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
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0E252E),
                borderRadius: BorderRadius.circular(AppRadii.tile),
                border: Border.all(color: const Color(0xFF234D5E)),
              ),
              child: Text(
                'Guidance: ${plan.disclaimer}',
                style: const TextStyle(
                  color: Color(0xFFB3DFEC),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final meal in plan.meals) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            meal.mealName,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        AppPill(label: '${meal.calories} kcal'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meal.description,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'P ${meal.proteinG}g  ·  C ${meal.carbsG}g  ·  F ${meal.fatG}g',
                      style: const TextStyle(
                        color: Color(0xFF7EC6E6),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool highlightValue;

  const _SummaryMetric({
    required this.icon,
    required this.label,
    required this.value,
    this.highlightValue = false,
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
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: highlightValue ? AppColors.lime : AppColors.textPrimary,
              fontSize: highlightValue ? 12 : 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
