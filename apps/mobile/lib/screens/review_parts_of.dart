import '../models.dart';
import '../widgets/review_parts.dart';

/// The widget for the parts of a new review (see [Review.isStructured]).
ReviewParts reviewPartsOf(Review r) {
  (String, String) pair(ReviewPoint p) => (p.what, p.why);
  final ReviewPoint? n = r.next;
  return ReviewParts(
    headline: r.headline,
    good: <(String, String)>[for (final ReviewPoint p in r.good) pair(p)],
    bad: <(String, String)>[for (final ReviewPoint p in r.bad) pair(p)],
    next: n == null ? null : pair(n),
  );
}
