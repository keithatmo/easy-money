import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/app/stats/widgets/cash_flow_sankey/cash_flow_sankey_data.dart';
import 'package:monekin/app/stats/widgets/cash_flow_sankey/cash_flow_sankey_layout.dart';

CashFlowSankeyData _data(List<double> sources, List<double> targets) {
  List<CashFlowNode> nodes(List<double> amounts) => [
    for (final amount in amounts)
      CashFlowNode(kind: CashFlowNodeKind.rest, amount: amount),
  ];

  return CashFlowSankeyData(
    sources: nodes(sources),
    targets: nodes(targets),
    total: sources.fold(0, (sum, amount) => sum + amount),
  );
}

CashFlowSankeyLayout _layout(
  List<double> sources,
  List<double> targets, {
  double minSlotHeight = 52,
}) => layoutCashFlowSankey(
  _data(sources, targets),
  width: 262,
  minSlotHeight: minSlotHeight,
);

void _expectInside(Rect rect, Size size) {
  expect(rect.left, greaterThanOrEqualTo(-0.001));
  expect(rect.top, greaterThanOrEqualTo(-0.001));
  expect(rect.right, lessThanOrEqualTo(size.width + 0.001));
  expect(rect.bottom, lessThanOrEqualTo(size.height + 0.001));
}

void main() {
  test('makes links as thick as their share of the total', () {
    final layout = _layout([750, 250], [1000]);

    expect(layout.sources.map((branch) => branch.thickness), [195, 65]);
    expect(layout.targets.single.thickness, 260);
    expect(layout.sources.first.bar.height, 195);
  });

  test('gives a tiny amount the minimum thickness and a full slot', () {
    final layout = _layout([9999, 1], [10000]);

    expect(layout.sources.last.thickness, 2);
    expect(layout.sources.last.labelSlot.height, 52);
  });

  for (final minSlotHeight in [52.0, 104.0]) {
    test('keeps slots of at least $minSlotHeight apart by 8', () {
      final layout = _layout(
        [500, 300, 100, 50, 25, 15, 10],
        [900, 40, 30, 20, 5, 3, 2],
        minSlotHeight: minSlotHeight,
      );

      for (final side in [layout.sources, layout.targets]) {
        for (var i = 1; i < side.length; i++) {
          expect(
            side[i].labelSlot.top - side[i - 1].labelSlot.bottom,
            closeTo(8, 0.001),
          );
        }
        for (final branch in side) {
          expect(
            branch.labelSlot.height,
            greaterThanOrEqualTo(minSlotHeight - 0.001),
          );
          expect(
            branch.bar.center.dy,
            closeTo(branch.labelSlot.center.dy, 0.001),
          );
        }
      }
    });
  }

  test('stays inside its bounds on a narrow screen', () {
    final layout = _layout(
      [500, 300, 100, 50, 25, 15, 10],
      [900, 40, 30, 20, 5, 3, 2],
    );

    expect(layout.size.width, 262);
    _expectInside(layout.totalBar, layout.size);
    for (final branch in [...layout.sources, ...layout.targets]) {
      _expectInside(branch.bar, layout.size);
      _expectInside(branch.labelSlot, layout.size);
      _expectInside(branch.link.getBounds(), layout.size);
    }
  });

  test('makes the total bar as high as the larger stack', () {
    final layout = _layout([1000], [995, 1, 1, 1, 1, 1]);

    expect(layout.totalBar.height, closeTo(995 / 1000 * 260 + 5 * 2, 0.001));
    expect(layout.totalBar.height, greaterThan(260));
  });

  test('centres the shorter column and the shorter stack', () {
    final layout = _layout([1000], [995, 1, 1, 1, 1, 1]);
    final source = layout.sources.single;

    expect(source.labelSlot.center.dy, closeTo(layout.size.height / 2, 0.001));
    expect(layout.totalBar.center.dy, closeTo(layout.size.height / 2, 0.001));
    expect(
      source.link.getBounds().bottom,
      closeTo(layout.totalBar.center.dy + source.thickness / 2, 0.001),
    );
  });
}
