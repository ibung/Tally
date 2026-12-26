import 'dart:math' as math;
import 'dart:ui';

/// Satu irisan donat: sudut awal dari arah jam 12 dan lebarnya, searah jarum jam (radian).
typedef DonutSlice = ({double start, double sweep});

const _fullCircle = 2 * math.pi;

/// Lebar terkecil sebuah irisan, supaya kategori 0,1% pun masih terlihat.
const minDonutSweep = 0.09;

/// Membagi lingkaran menurut [amounts]. Irisan yang terlalu tipis dilebarkan sampai
/// [minDonutSweep] dan irisan lain mengalah sesuai porsinya. Hanya gambarnya yang disesuaikan;
/// angka di layar tetap dari nominal asli.
List<DonutSlice> donutSlices(List<int> amounts) {
  final total = amounts.fold<int>(0, (a, b) => a + b);
  if (total <= 0) return const [];

  final least = math.min(minDonutSweep, _fullCircle / amounts.length / 2);
  final widened = <int>{};
  var perRupiah = _fullCircle / total;
  while (true) {
    final thin = [
      for (var i = 0; i < amounts.length; i++)
        if (!widened.contains(i) && amounts[i] * perRupiah < least) i,
    ];
    if (thin.isEmpty) break;
    widened.addAll(thin);
    final rest = total - widened.fold<int>(0, (sum, i) => sum + amounts[i]);
    perRupiah = (_fullCircle - widened.length * least) / rest;
  }

  final slices = <DonutSlice>[];
  var start = 0.0;
  for (var i = 0; i < amounts.length; i++) {
    final sweep = widened.contains(i) ? least : amounts[i] * perRupiah;
    slices.add((start: start, sweep: sweep));
    start += sweep;
  }
  return slices;
}

/// Irisan yang diketuk, dengan [position] dihitung dari pusat donat. Null jika di luar cincin.
int? donutSliceAt(
  List<DonutSlice> slices,
  Offset position, {
  required double innerRadius,
  required double outerRadius,
}) {
  if (slices.isEmpty || position.distance < innerRadius || position.distance > outerRadius) return null;
  final angle = (position.direction + math.pi / 2) % _fullCircle;
  final index = slices.indexWhere((s) => angle < s.start + s.sweep);
  // Pembulatan bisa menyisakan celah tipis sebelum jam 12.
  return index < 0 ? slices.length - 1 : index;
}

/// Bentuk irisan bersudut bulat dengan celah selebar [gap] yang sama dari dalam sampai luar.
/// Null jika irisannya terlalu tipis untuk digambar, misalnya di awal animasi.
Path? donutSlicePath(
  DonutSlice slice, {
  required Offset center,
  required double innerRadius,
  required double outerRadius,
  required double gap,
  required double cornerRadius,
}) {
  final outer = Rect.fromCircle(center: center, radius: outerRadius);
  final inner = Rect.fromCircle(center: center, radius: innerRadius);
  if (slice.sweep >= _fullCircle - 1e-6) {
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(outer)
      ..addOval(inner);
  }

  final halfGap = gap / 2;
  var corner = cornerRadius;
  if (slice.sweep < math.pi) {
    // Sudut terbesar yang masih muat di sisi dalam, bagian irisan yang paling sempit.
    final s = math.sin(slice.sweep / 2);
    corner = math.min(corner, (innerRadius * s - halfGap) / (1 - s));
  }
  if (corner <= 0) return null;

  final from = slice.start - math.pi / 2;
  final to = from + slice.sweep;
  final inset = halfGap + corner;
  final outerCenter = outerRadius - corner;
  final innerCenter = innerRadius + corner;
  final outerAngle = math.asin(inset / outerCenter);
  final innerAngle = math.asin(inset / innerCenter);
  final outerEdge = math.sqrt(outerCenter * outerCenter - inset * inset);
  final innerEdge = math.sqrt(innerCenter * innerCenter - inset * inset);

  // Titik di sisi lurus irisan, digeser setengah celah dari garis sudut [angle].
  Offset edge(double angle, double distance, double shift) =>
      center + Offset.fromDirection(angle, distance) + Offset.fromDirection(angle + math.pi / 2, shift);
  Offset onCircle(double angle, double radius) => center + Offset.fromDirection(angle, radius);

  final round = Radius.circular(corner);
  final start = edge(from, outerEdge, halfGap);
  final bottom = edge(to, innerEdge, -halfGap);
  return Path()
    ..moveTo(start.dx, start.dy)
    ..arcToPoint(onCircle(from + outerAngle, outerRadius), radius: round)
    ..arcTo(outer, from + outerAngle, math.max(0.0, slice.sweep - 2 * outerAngle), false)
    ..arcToPoint(edge(to, outerEdge, -halfGap), radius: round)
    ..lineTo(bottom.dx, bottom.dy)
    ..arcToPoint(onCircle(to - innerAngle, innerRadius), radius: round)
    ..arcTo(inner, to - innerAngle, -math.max(0.0, slice.sweep - 2 * innerAngle), false)
    ..arcToPoint(edge(from, innerEdge, halfGap), radius: round)
    ..close();
}
