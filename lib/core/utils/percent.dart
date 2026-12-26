/// Persentase tiap angka terhadap totalnya, satu desimal, dibulatkan dengan sisa terbesar supaya
/// jumlahnya tepat 100,0%. Bagian yang terlalu kecil ditulis "<0,1%", bukan "0,0%".
List<String> percentLabels(List<int> amounts) {
  final total = amounts.fold<int>(0, (a, b) => a + b);
  if (total <= 0) return List.filled(amounts.length, '0%');

  final tenths = [for (final a in amounts) a * 1000 ~/ total];
  final left = 1000 - tenths.fold<int>(0, (a, b) => a + b);
  final byRemainder = [for (var i = 0; i < amounts.length; i++) i]
    ..sort((a, b) => (amounts[b] * 1000 % total).compareTo(amounts[a] * 1000 % total));
  for (final i in byRemainder.take(left)) {
    tenths[i]++;
  }

  return [
    for (var i = 0; i < amounts.length; i++)
      if (tenths[i] == 0 && amounts[i] > 0) '<0,1%' else '${tenths[i] ~/ 10},${tenths[i] % 10}%',
  ];
}
