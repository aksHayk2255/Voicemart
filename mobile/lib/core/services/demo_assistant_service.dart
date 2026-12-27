import '../../data/demo_catalog.dart';
import '../../models/product.dart';
import '../../models/shopping_plan.dart';
import 'voice_command_parser.dart';

/// Result produced by the local Phase 2/3 demonstration voice assistant parser.
class DemoAssistantReply {
  const DemoAssistantReply({
    required this.spokenReply,
    this.plan,
    this.matchedProducts = const [],
    this.suggestedRoute,
    this.actionLabel,
    this.parsedCommand,
  });

  final String spokenReply;
  final ShoppingPlan? plan;
  final List<Product> matchedProducts;
  final String? suggestedRoute;
  final String? actionLabel;
  final ParsedVoiceCommand? parsedCommand;
}

/// Delegates voice prompt processing to [VoiceCommandParser] using local demo data.
class DemoAssistantService {
  DemoAssistantService._();

  static DemoAssistantReply processPrompt(
    String rawPrompt, {
    ShoppingPlan? activePlan,
    int cartCount = 0,
    double cartTotal = 0,
    VoiceSessionContext context = const VoiceSessionContext(),
  }) {
    final parsed = VoiceCommandParser.parse(
      rawPrompt,
      activePlan: activePlan ?? DemoCatalog.defaultStudySetupPlan(),
      cartCount: cartCount,
      cartTotal: cartTotal,
      context: context,
    );

    return DemoAssistantReply(
      spokenReply: parsed.spokenReply,
      plan: parsed.updatedPlan,
      matchedProducts: parsed.matchedProducts,
      suggestedRoute: parsed.suggestedRoute,
      actionLabel: parsed.actionLabel,
      parsedCommand: parsed,
    );
  }
}
