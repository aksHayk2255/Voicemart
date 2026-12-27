import 'package:flutter_test/flutter_test.dart';

import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/voice_command_parser.dart';
import 'package:voicemart_ai/data/demo_catalog.dart';

void main() {
  group('VoiceCommandParser Phase 3 commands', () {
    test('parses multi-item study bundle under ₹10,000', () {
      final plan = DemoCatalog.defaultStudySetupPlan();
      final result = VoiceCommandParser.parse(
        'I need a chair, table and lamp under ₹10,000.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
      );

      expect(result.intent, VoiceCommandIntent.createShoppingPlan);
      expect(result.updatedPlan, isNotNull);
      expect(result.updatedPlan!.totalCost, 9500);
      expect(result.updatedPlan!.remainingBudget, 500);
      expect(result.suggestedRoute, AppConstants.routeShoppingPlan);
    });

    test('parses "Search for laptops" and follow-up "Show cheaper alternatives"',
        () {
      final plan = DemoCatalog.defaultStudySetupPlan();
      final searchResult = VoiceCommandParser.parse(
        'Search for laptops.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
      );

      expect(searchResult.intent, VoiceCommandIntent.searchProducts);
      expect(
        searchResult.matchedProducts.any((p) => p.name.contains('Laptop')),
        isTrue,
      );
      expect(searchResult.suggestedRoute, AppConstants.routeSearch);

      // Context-aware follow-up
      final cheaperResult = VoiceCommandParser.parse(
        'Show cheaper alternatives.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: searchResult.nextContext,
      );
      expect(cheaperResult.intent, VoiceCommandIntent.showCheaperAlternatives);
      expect(cheaperResult.matchedProducts.length, greaterThanOrEqualTo(2));
      expect(
        cheaperResult.matchedProducts.first.priceInr <=
            cheaperResult.matchedProducts.last.priceInr,
        isTrue,
      );
    });

    test('changes chair, changes lamp, removes table, repeats plan, and tells total',
        () {
      var plan = DemoCatalog.defaultStudySetupPlan();
      var ctx = const VoiceSessionContext();

      // Change the chair
      final changeChair = VoiceCommandParser.parse(
        'Change the chair.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: ctx,
      );
      expect(changeChair.intent, VoiceCommandIntent.changePlanItem);
      expect(changeChair.updatedPlan, isNotNull);
      plan = changeChair.updatedPlan!;
      ctx = changeChair.nextContext;
      expect(plan.items.first.product.id, isNot('furn-chair-01'));

      // Change the lamp
      final changeLamp = VoiceCommandParser.parse(
        'Change the lamp.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: ctx,
      );
      expect(changeLamp.intent, VoiceCommandIntent.changePlanItem);
      expect(changeLamp.updatedPlan, isNotNull);
      plan = changeLamp.updatedPlan!;
      ctx = changeLamp.nextContext;
      expect(plan.items.last.product.id, isNot('light-lamp-01'));

      // Remove the table
      final removeTable = VoiceCommandParser.parse(
        'Remove the table.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: ctx,
      );
      expect(removeTable.intent, VoiceCommandIntent.removePlanItem);
      expect(removeTable.updatedPlan!.items.length, 2);
      plan = removeTable.updatedPlan!;
      ctx = removeTable.nextContext;

      // Repeat my shopping plan
      final repeatPlan = VoiceCommandParser.parse(
        'Repeat my shopping plan.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: ctx,
      );
      expect(repeatPlan.intent, VoiceCommandIntent.repeatShoppingPlan);
      expect(repeatPlan.spokenReply, contains('Total is'));

      // Tell me the total
      final totalRes = VoiceCommandParser.parse(
        'Tell me the total.',
        activePlan: plan,
        cartCount: 0,
        cartTotal: 0,
        context: repeatPlan.nextContext,
      );
      expect(totalRes.intent, VoiceCommandIntent.tellTotal);
      expect(totalRes.spokenReply, contains('total'));
    });

    test('handles open cart, go to checkout, and cancel shopping', () {
      final plan = DemoCatalog.defaultStudySetupPlan();

      final openCart = VoiceCommandParser.parse(
        'Open my cart.',
        activePlan: plan,
        cartCount: 3,
        cartTotal: 9500,
      );
      expect(openCart.intent, VoiceCommandIntent.openCart);
      expect(openCart.suggestedRoute, AppConstants.routeCart);
      expect(openCart.spokenReply, contains('₹9,500'));

      final checkout = VoiceCommandParser.parse(
        'Go to checkout.',
        activePlan: plan,
        cartCount: 3,
        cartTotal: 9500,
        context: openCart.nextContext,
      );
      expect(checkout.intent, VoiceCommandIntent.goToCheckout);
      expect(checkout.suggestedRoute, AppConstants.routeCheckout);

      final cancel = VoiceCommandParser.parse(
        'Cancel shopping.',
        activePlan: plan,
        cartCount: 3,
        cartTotal: 9500,
      );
      expect(cancel.intent, VoiceCommandIntent.cancelShopping);
      expect(cancel.clearCartAndPlan, isTrue);
    });
  });
}
