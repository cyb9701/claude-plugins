/// 목록 화면의 요약 숫자를 계산한다.
class SampleStats {
  const SampleStats._();

  /// [values] 의 평균을 정수로 반올림해 돌려준다. 빈 목록이면 0 이다.
  static int average(List<int> values) {
    final sum = values.fold<int>(0, (total, value) => total + value);
    return (sum / values.length).round();
  }

  /// [values] 의 마지막 [count] 개를 돌려준다. 원소가 [count] 개보다 적으면 있는 것만 돌려준다.
  static List<int> latest(List<int> values, int count) {
    return values.sublist(values.length - count);
  }

  /// [total] 개를 [pageSize] 개씩 나눌 때의 페이지 수다. 남는 원소가 있으면 한 페이지를 더한다.
  static int pageCount(int total, int pageSize) {
    return total ~/ pageSize;
  }
}
