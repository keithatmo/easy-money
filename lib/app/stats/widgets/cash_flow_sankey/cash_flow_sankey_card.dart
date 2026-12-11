import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:monekin/app/stats/widgets/cash_flow_sankey/cash_flow_sankey_data.dart';
import 'package:monekin/app/stats/widgets/cash_flow_sankey/cash_flow_sankey_layout.dart';
import 'package:monekin/core/database/services/transaction/transaction_service.dart';
import 'package:monekin/core/extensions/color.extensions.dart';
import 'package:monekin/core/models/date-utils/date_period_state.dart';
import 'package:monekin/core/presentation/app_colors.dart';
import 'package:monekin/core/presentation/widgets/no_results.dart';
import 'package:monekin/core/presentation/widgets/number_ui_formatters/currency_displayer.dart';
import 'package:monekin/core/presentation/widgets/transaction_filter/transaction_filter_set.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

const _minLabelSlotHeight = 52.0;
const _labelBarGap = 6.0;

class CashFlowSankeyCard extends StatelessWidget {
  const CashFlowSankeyCard({
    super.key,
    required this.filters,
    required this.dateRangeService,
  });

  final TransactionFilterSet filters;
  final DatePeriodState dateRangeService;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return StreamBuilder(
      stream: TransactionService.instance
          .getTransactions(
            filters: cashFlowSankeyFilters(
              filters,
              startDate: dateRangeService.startDate,
              endDate: dateRangeService.endDate,
            ),
            onlyPosted: true,
          )
          .map(buildCashFlowSankeyData),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const LinearProgressIndicator();
        }

        final data = snapshot.data!;

        if (data.isEmpty) {
          return SizedBox(
            height: 240,
            child: NoResults(
              showIllustration: false,
              icon: Icons.account_tree_outlined,
              description: t.general.insufficient_data,
            ),
          );
        }

        return _CashFlowSankeyDiagram(data: data);
      },
    );
  }
}

class _CashFlowSankeyDiagram extends StatelessWidget {
  const _CashFlowSankeyDiagram({required this.data});

  final CashFlowSankeyData data;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = textTheme.bodySmall!;
    final amountStyle = labelStyle.copyWith(fontWeight: FontWeight.w700);

    final minSlotHeight = math.max(
      _minLabelSlotHeight,
      [labelStyle, amountStyle, labelStyle].fold<double>(
        0,
        (height, style) => height + _lineHeight(context, style),
      ),
    );

    return Column(
      children: [
        Text(t.stats.cash_flow_total, style: labelStyle),
        CurrencyDisplayer(
          amountToConvert: data.total,
          integerStyle: textTheme.titleMedium!.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final layout = layoutCashFlowSankey(
              data,
              width: constraints.maxWidth,
              minSlotHeight: minSlotHeight,
            );
            final branches = [...layout.sources, ...layout.targets];

            return SizedBox(
              width: layout.size.width,
              height: layout.size.height,
              child: Stack(
                children: [
                  CustomPaint(
                    size: layout.size,
                    painter: _CashFlowSankeyPainter(
                      layout: layout,
                      colors: [
                        for (final branch in branches)
                          _nodeColor(context, branch.node),
                      ],
                      totalColor: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  for (final branch in layout.sources)
                    Positioned.fromRect(
                      rect: branch.labelSlot,
                      child: _buildLabel(
                        context,
                        branch.node,
                        isSource: true,
                        labelStyle: labelStyle,
                        amountStyle: amountStyle,
                      ),
                    ),
                  for (final branch in layout.targets)
                    Positioned.fromRect(
                      rect: branch.labelSlot,
                      child: _buildLabel(
                        context,
                        branch.node,
                        isSource: false,
                        labelStyle: labelStyle,
                        amountStyle: amountStyle,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildLabel(
    BuildContext context,
    CashFlowNode node, {
    required bool isSource,
    required TextStyle labelStyle,
    required TextStyle amountStyle,
  }) {
    final t = Translations.of(context);
    final textAlign = isSource ? TextAlign.right : TextAlign.left;

    return Padding(
      padding: EdgeInsets.only(
        left: isSource ? 0 : _labelBarGap,
        right: isSource ? _labelBarGap : 0,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            switch (node.kind) {
              CashFlowNodeKind.category => node.category!.name,
              CashFlowNodeKind.rest => t.stats.cash_flow_rest,
              CashFlowNodeKind.remaining => t.stats.cash_flow_remaining,
              CashFlowNodeKind.shortfall => t.stats.cash_flow_shortfall,
            },
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: labelStyle,
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: isSource ? Alignment.centerRight : Alignment.centerLeft,
            child: CurrencyDisplayer(
              amountToConvert: node.amount,
              integerStyle: amountStyle,
            ),
          ),
          Text(
            NumberFormat.decimalPercentPattern(
              decimalDigits: 1,
            ).format(node.amount / data.total),
            maxLines: 1,
            textAlign: textAlign,
            style: labelStyle.copyWith(color: AppColors.of(context).textHint),
          ),
        ],
      ),
    );
  }

  double _lineHeight(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: '0',
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();

    return height;
  }

  Color _nodeColor(BuildContext context, CashFlowNode node) {
    return switch (node.kind) {
      CashFlowNodeKind.category => ColorHex.get(node.category!.color),
      CashFlowNodeKind.rest => AppColors.of(context).textHint,
      CashFlowNodeKind.remaining => AppColors.of(context).success,
      CashFlowNodeKind.shortfall => AppColors.of(context).danger,
    };
  }
}

class _CashFlowSankeyPainter extends CustomPainter {
  const _CashFlowSankeyPainter({
    required this.layout,
    required this.colors,
    required this.totalColor,
  });

  final CashFlowSankeyLayout layout;
  final List<Color> colors;
  final Color totalColor;

  @override
  void paint(Canvas canvas, Size size) {
    final branches = [...layout.sources, ...layout.targets];

    for (var i = 0; i < branches.length; i++) {
      canvas
        ..drawPath(
          branches[i].link,
          Paint()..color = colors[i].withValues(alpha: 0.35),
        )
        ..drawRect(branches[i].bar, Paint()..color = colors[i]);
    }

    canvas.drawRect(layout.totalBar, Paint()..color = totalColor);
  }

  @override
  bool shouldRepaint(_CashFlowSankeyPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.totalColor != totalColor;
}
