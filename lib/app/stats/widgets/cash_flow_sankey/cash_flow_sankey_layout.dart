import 'dart:math' as math;
import 'dart:ui';

import 'package:monekin/app/stats/widgets/cash_flow_sankey/cash_flow_sankey_data.dart';

const _labelWidthFraction = 0.35;
const _barWidth = 8.0;
const _flowHeight = 260.0;
const _minThickness = 2.0;
const _slotGap = 8.0;

class CashFlowBranch {
  const CashFlowBranch({
    required this.node,
    required this.bar,
    required this.labelSlot,
    required this.link,
    required this.thickness,
  });

  final CashFlowNode node;
  final Rect bar;
  final Rect labelSlot;
  final Path link;
  final double thickness;
}

class CashFlowSankeyLayout {
  const CashFlowSankeyLayout({
    required this.size,
    required this.totalBar,
    required this.sources,
    required this.targets,
  });

  final Size size;
  final Rect totalBar;
  final List<CashFlowBranch> sources;
  final List<CashFlowBranch> targets;
}

CashFlowSankeyLayout layoutCashFlowSankey(
  CashFlowSankeyData data, {
  required double width,
  required double minSlotHeight,
}) {
  double thicknessOf(CashFlowNode node) =>
      math.max(_minThickness, node.amount / data.total * _flowHeight);

  double slotOf(CashFlowNode node) =>
      math.max(thicknessOf(node), minSlotHeight);

  double stackOf(List<CashFlowNode> nodes) =>
      nodes.fold(0, (sum, node) => sum + thicknessOf(node));

  double columnOf(List<CashFlowNode> nodes) => nodes.fold(
    math.max(0, nodes.length - 1) * _slotGap,
    (sum, node) => sum + slotOf(node),
  );

  final totalHeight = math.max(stackOf(data.sources), stackOf(data.targets));
  final height = [
    columnOf(data.sources),
    columnOf(data.targets),
    totalHeight,
  ].reduce(math.max);

  final labelWidth = width * _labelWidthFraction;
  final totalBar = Rect.fromLTWH(
    (width - _barWidth) / 2,
    (height - totalHeight) / 2,
    _barWidth,
    totalHeight,
  );

  List<CashFlowBranch> branchesOf(
    List<CashFlowNode> nodes, {
    required bool isSource,
  }) {
    final barLeft = isSource ? labelWidth : width - labelWidth - _barWidth;
    var slotTop = (height - columnOf(nodes)) / 2;
    var stackTop = totalBar.top + (totalHeight - stackOf(nodes)) / 2;
    final branches = <CashFlowBranch>[];

    for (final node in nodes) {
      final thickness = thicknessOf(node);
      final slotHeight = slotOf(node);
      final bar = Rect.fromLTWH(
        barLeft,
        slotTop + (slotHeight - thickness) / 2,
        _barWidth,
        thickness,
      );

      branches.add(
        CashFlowBranch(
          node: node,
          bar: bar,
          labelSlot: Rect.fromLTWH(
            isSource ? 0 : width - labelWidth,
            slotTop,
            labelWidth,
            slotHeight,
          ),
          link: isSource
              ? _link(
                  Offset(bar.right, bar.top),
                  Offset(totalBar.left, stackTop),
                  thickness,
                )
              : _link(
                  Offset(totalBar.right, stackTop),
                  Offset(bar.left, bar.top),
                  thickness,
                ),
          thickness: thickness,
        ),
      );

      slotTop += slotHeight + _slotGap;
      stackTop += thickness;
    }

    return branches;
  }

  return CashFlowSankeyLayout(
    size: Size(width, height),
    totalBar: totalBar,
    sources: branchesOf(data.sources, isSource: true),
    targets: branchesOf(data.targets, isSource: false),
  );
}

Path _link(Offset start, Offset end, double thickness) {
  final middle = (start.dx + end.dx) / 2;

  return Path()
    ..moveTo(start.dx, start.dy)
    ..cubicTo(middle, start.dy, middle, end.dy, end.dx, end.dy)
    ..lineTo(end.dx, end.dy + thickness)
    ..cubicTo(
      middle,
      end.dy + thickness,
      middle,
      start.dy + thickness,
      start.dx,
      start.dy + thickness,
    )
    ..close();
}
