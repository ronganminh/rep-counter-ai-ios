/// Định nghĩa bài tập: tín hiệu 1 chiều + ngưỡng + khung hướng dẫn đặt người.
///
/// Cùng cấu trúc với `PROFILES` trong notebook Python: lõi đếm không biết gì về
/// bài tập, mỗi bài chỉ khác cách rút ra một con số từ bộ keypoint.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'core/i18n/app_strings.dart';

/// Hướng thân người mà bài tập yêu cầu — dùng để vẽ khung và chấm tư thế.
enum BodyOrientation { horizontal, vertical }

/// Cách gộp tín hiệu hai tay.
///
/// [perArm] đếm riêng từng tay rồi gộp rep trùng thời điểm — đúng cho bài có thể
/// tập xen kẽ hoặc một tay (cuốn tạ).
///
/// [mean] lấy trung bình hai tay rồi đếm một lần — bắt buộc cho bài mà hai tay
/// ràng buộc cứng cùng pha (hít đất). Đếm riêng ở những bài này sẽ khuếch đại lỗi
/// pose gán nhầm tay trái/phải: hai tay lệch 0.5-0.7 s, không đủ gần để gộp, nên
/// mỗi lần nhầm sinh thêm một rep ma. Đo trên video thật: 120 rep ở nơi thực tế
/// chỉ có ~97.
enum CombineArms { perArm, mean }

class Landmarks {
  Landmarks(this._m);

  final Map<PoseLandmarkType, PoseLandmark> _m;

  factory Landmarks.fromPose(Pose pose) => Landmarks(pose.landmarks);

  PoseLandmark? get(PoseLandmarkType t) => _m[t];

  /// Toạ độ, hoặc null nếu thiếu điểm / độ tin cậy dưới [minLikelihood].
  Offset? pt(PoseLandmarkType t, {double minLikelihood = 0.5}) {
    final l = _m[t];
    if (l == null || l.likelihood < minLikelihood) return null;
    return Offset(l.x, l.y);
  }

  Offset? mid(PoseLandmarkType a, PoseLandmarkType b,
      {double minLikelihood = 0.5}) {
    final pa = pt(a, minLikelihood: minLikelihood);
    final pb = pt(b, minLikelihood: minLikelihood);
    if (pa == null || pb == null) return null;
    return Offset((pa.dx + pb.dx) / 2, (pa.dy + pb.dy) / 2);
  }

  /// Bề rộng vai — thước đo tỉ lệ ổn định nhất, không đổi theo tư thế tay.
  ///
  /// Trả null khi bất thường: lúc pose sập hai vai dồn về một điểm, mọi tín hiệu
  /// chia cho nó sẽ bắn lên hàng chục lần. Notebook đã dính đúng lỗi này.
  double? shoulderWidth({double minLikelihood = 0.5}) {
    final l = pt(PoseLandmarkType.leftShoulder, minLikelihood: minLikelihood);
    final r = pt(PoseLandmarkType.rightShoulder, minLikelihood: minLikelihood);
    if (l == null || r == null) return null;
    final w = (l - r).distance;
    return w < 1e-3 ? null : w;
  }
}

double? _angleAt(Offset? a, Offset? b, Offset? c) {
  if (a == null || b == null || c == null) return null;
  final v1 = a - b, v2 = c - b;
  final n1 = v1.distance, n2 = v2.distance;
  if (n1 < 1e-3 || n2 < 1e-3) return null;
  final cos = (v1.dx * v2.dx + v1.dy * v2.dy) / (n1 * n2);
  return math.acos(cos.clamp(-1.0, 1.0)) * 180 / math.pi;
}

/// Một tín hiệu trả về giá trị cho tay trái và tay phải (null nếu không tính được).
typedef SignalFn = ({double? left, double? right}) Function(
    Landmarks lm, double minLikelihood);

({double? left, double? right}) _elbowAngle(Landmarks lm, double ml) => (
      left: _angleAt(
        lm.pt(PoseLandmarkType.leftShoulder, minLikelihood: ml),
        lm.pt(PoseLandmarkType.leftElbow, minLikelihood: ml),
        lm.pt(PoseLandmarkType.leftWrist, minLikelihood: ml),
      ),
      right: _angleAt(
        lm.pt(PoseLandmarkType.rightShoulder, minLikelihood: ml),
        lm.pt(PoseLandmarkType.rightElbow, minLikelihood: ml),
        lm.pt(PoseLandmarkType.rightWrist, minLikelihood: ml),
      ),
    );

/// Cuốn tạ: độ cao cổ tay so với khuỷu, chia cho cánh tay trên
/// ((y_khuỷu - y_cổtay) / |vai - khuỷu|, kẹp trong [-1, 1]): tay buông ≈ -0,85,
/// đỉnh cuốn ≈ +0,3..+1 (L-D62).
///
/// Trước đây chia cho cẳng tay (độ nghiêng cẳng tay). Cuốn về phía máy thì
/// cẳng tay co lại còn vài pixel và trên ML Kit (iOS/Android) giá trị đó nhảy
/// dấu giữa hai khung, nên sót rep cuối set; cánh tay trên giữ thước đo ổn định.
///
/// Bỏ (null) tay đang giơ cao: khuỷu ngang vai trở lên, cổ tay cao hơn vai quá
/// nửa cánh tay trên, hoặc cổ tay đã qua vai khi khuỷu nhấc lên (< 0,9 cánh
/// tay trên dưới vai) — vươn vai, gãi đầu, gồng khoe cơ. Trên video của owner
/// đỉnh rep thật có cổ tay dưới vai và khuỷu ≥ 0,78 cánh tay trên dưới vai;
/// khung đầu của cú vươn tay lúc nghỉ (543 s) có cổ tay +0,29 trên vai, khuỷu
/// 0,84. Tay bị bỏ thì tracker của tay đó huỷ chu kỳ đang dở.
///
/// Khi cả hai tay cùng ở trên mức ngang (> 0) mà lệch nhau quá [_curlEchoGap],
/// tay thấp hơn bị giữ ở 0: quay nghiêng, ML Kit vẽ tay phía xa nhái theo tay
/// gần, trễ 0,4–0,8 s, thành rep đôi (Pexels 34957899). Giữ ở 0 chứ không
/// null để không huỷ chu kỳ của tay đó.
({double? left, double? right}) _curlForearmTilt(Landmarks lm, double ml) {
  if (_curlBentOver(lm, ml)) return (left: null, right: null);
  double? one(PoseLandmarkType sh, PoseLandmarkType el, PoseLandmarkType wr) {
    final e = lm.pt(el, minLikelihood: ml);
    final w = lm.pt(wr, minLikelihood: ml);
    final s = lm.pt(sh, minLikelihood: ml);
    if (e == null || w == null || s == null) return null;
    final upper = (e - s).distance;
    if (upper < 1e-3) return null;
    if ((e.dy - s.dy) / upper < _curlElbowBelowShoulderMin) return null;
    if ((s.dy - w.dy) / upper > _curlWristAboveShoulderMax) return null;
    if ((s.dy - w.dy) / upper > 0 &&
        (e.dy - s.dy) / upper < _curlElbowLiftedMax) {
      return null;
    }
    return ((e.dy - w.dy) / upper).clamp(-1.0, 1.0);
  }

  var l = one(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow,
      PoseLandmarkType.leftWrist);
  var r = one(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow,
      PoseLandmarkType.rightWrist);
  if (l != null && r != null && l > 0 && r > 0 &&
      (l - r).abs() > _curlEchoGap) {
    if (l < r) {
      l = 0;
    } else {
      r = 0;
    }
  }
  return (left: l, right: r);
}

const _curlEchoGap = 0.1;
const _curlElbowLiftedMax = 0.9;

/// Thân gập về phía máy (cúi đặt tạ xuống, nhặt tạ): chiều cao thân trên ảnh
/// ngắn hơn đùi. Đứng thẳng thì thân ≥ 1,16 lần đùi ở mọi rep thật của ba
/// clip đo; lúc cúi đặt tạ (Pexels 35075300, 36–37 s) còn 0,48–0,84 và cú
/// cuốn nửa chừng lúc đó từng thành rep thừa. Không thấy gối thì bỏ qua.
bool _curlBentOver(Landmarks lm, double ml) {
  final sh = lm.mid(
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      minLikelihood: ml);
  final hp = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml);
  final knees = [
    lm.pt(PoseLandmarkType.leftKnee, minLikelihood: ml),
    lm.pt(PoseLandmarkType.rightKnee, minLikelihood: ml),
  ].whereType<Offset>().toList();
  if (sh == null || hp == null || knees.isEmpty) return false;
  final kneeY = knees.map((k) => k.dy).reduce((a, b) => a + b) / knees.length;
  final thigh = kneeY - hp.dy;
  if (thigh <= 0) return false;
  return (hp.dy - sh.dy) < thigh * _curlTorsoToThighMin;
}

const _curlTorsoToThighMin = 1.0;
const _curlElbowBelowShoulderMin = 0.4;
const _curlWristAboveShoulderMax = 0.5;

/// Cỡ người cho placement của cuốn tạ: lớn hơn giữa bề rộng vai và 0,6 lần
/// thân (giữa vai -> giữa hông). Quay nghiêng hoặc chéo, hai vai chồng lên nhau
/// nên bề rộng vai chỉ còn 8–20% cạnh ngắn dù người chiếm gần hết khung (thân
/// 43–83%, Pexels 34957899 / 35075300) và bị báo `tooFar`. Quay trực diện
/// (video owner) vai ≈ 0,65 thân, nên số đo cũ không đổi.
double? _curlBodySize(Landmarks lm, double ml) {
  final sw = lm.shoulderWidth(minLikelihood: ml);
  final sh = lm.mid(
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      minLikelihood: ml);
  final hp = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml);
  final torso = sh == null || hp == null ? null : (hp - sh).distance;
  if (sw == null && torso == null) return null;
  return math.max(sw ?? 0, (torso ?? 0) * _curlTorsoToShoulders);
}

const _curlTorsoToShoulders = 0.6;

({double? left, double? right}) _wristAboveNose(Landmarks lm, double ml) {
  final nose = lm.pt(PoseLandmarkType.nose, minLikelihood: ml);
  final sw = lm.shoulderWidth(minLikelihood: ml);
  if (nose == null || sw == null) return (left: null, right: null);
  double? one(PoseLandmarkType t) {
    final w = lm.pt(t, minLikelihood: ml);
    return w == null ? null : (nose.dy - w.dy) / sw;
  }

  return (
    left: one(PoseLandmarkType.leftWrist),
    right: one(PoseLandmarkType.rightWrist)
  );
}

/// Cổ tay có đang ở ngang vai trở lên không — tức là đang bám xà.
///
/// Đo trên video kéo xà thật (IMG_8708, 7359 khung), tính theo
/// (y_vai - y_cổtay) / bề rộng vai:
///
///   - treo thẳng tay:        >= 2.0
///   - lên đỉnh (cằm qua xà): 0.04 .. 1.5 — vai lên sát xà nên gần 0
///   - đứng nghỉ giữa set:    <= 0.07 ở 98% khung
///
/// Ngưỡng -0.3 giữ trọn đỉnh rep mà vẫn loại người đứng thả tay. Ngưỡng 0.5
/// (thử trước) chặn chính đỉnh rep và làm mất 60% số rep.
const _pullUpGateMargin = -0.3;

bool _handsAtBarLevel(Landmarks lm, double ml) {
  final ls = lm.pt(PoseLandmarkType.leftShoulder, minLikelihood: ml);
  final rs = lm.pt(PoseLandmarkType.rightShoulder, minLikelihood: ml);
  final sw = lm.shoulderWidth(minLikelihood: ml);
  if (ls == null || rs == null || sw == null) return false;
  final wrists = [
    lm.pt(PoseLandmarkType.leftWrist, minLikelihood: ml),
    lm.pt(PoseLandmarkType.rightWrist, minLikelihood: ml),
  ].whereType<Offset>().toList();
  if (wrists.isEmpty) return false;
  final wristY =
      wrists.map((w) => w.dy).reduce((a, b) => a + b) / wrists.length;
  final shoulderY = (ls.dy + rs.dy) / 2;
  return (shoulderY - wristY) / sw > _pullUpGateMargin;
}

/// Chỉ mở bộ đếm hít đất khi hai tay đang chống xuống sàn.
///
/// Góc khuỷu tay của người ngồi cầm điện thoại vẫn có thể đi qua đầy đủ hai
/// ngưỡng 100°/140° và trông hệt một rep đối với bộ đếm một chiều. Camera lại
/// quay trực diện nên trục vai-hông của tư thế ngồi và hít đất đều gần thẳng
/// đứng trong ảnh; chỉ kiểm hướng thân không phân biệt được hai trường hợp.
///
/// Ở góc quay trực diện, tư thế chống đẩy có hai cổ tay mở rộng và hai gối thu
/// vào phía sau. Không dùng vị trí dọc cổ tay-hông làm điều kiện bắt buộc: phép
/// chiếu ở nhiều góc camera thật đảo thứ tự đó trong phần lớn một rep.
///
/// Khi thấy đủ hai gối, dùng chúng làm bằng chứng chính: người ngồi
/// xếp bằng có hai gối mở rộng bằng hoặc hơn hai cổ tay. So sánh mọi khoảng
/// cách theo bề rộng vai để không phụ thuộc độ phân giải hay khoảng cách máy.
bool _handsInPushUpSupport(Landmarks lm, double ml) {
  final leftWrist = lm.pt(PoseLandmarkType.leftWrist, minLikelihood: ml);
  final rightWrist = lm.pt(PoseLandmarkType.rightWrist, minLikelihood: ml);
  final hips = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml);
  final shoulderWidth = lm.shoulderWidth(minLikelihood: ml);
  if (leftWrist == null ||
      rightWrist == null ||
      hips == null ||
      shoulderWidth == null) {
    return false;
  }

  final wristWidth = (leftWrist.dx - rightWrist.dx).abs();
  if (wristWidth < shoulderWidth * 0.75) return false;

  final leftKnee = lm.pt(PoseLandmarkType.leftKnee, minLikelihood: ml);
  final rightKnee = lm.pt(PoseLandmarkType.rightKnee, minLikelihood: ml);
  if (leftKnee != null && rightKnee != null) {
    final kneeWidth = (leftKnee.dx - rightKnee.dx).abs();
    // Ở 269 mốc lấy mẫu nằm trong 9 khoảng nghỉ của fixture thật, quy tắc này
    // chặn 269/269; các mốc chống đẩy có knee/shoulder chủ yếu 0.3-0.7.
    final clearlySeated =
        kneeWidth >= shoulderWidth * 0.90 && kneeWidth >= wristWidth * 0.70;
    if (clearlySeated) return false;
    return true;
  }

  // Khi gối tạm mất, chỉ dùng dấu hiệu cổ tay thấp hơn hông làm fallback.
  // Không bắt buộc điều này khi thấy gối: ở nhiều góc camera thật, phép chiếu
  // khiến cổ tay có thể nằm ngang hoặc cao hơn hông dù người vẫn đang chống.
  final wristsBelowHips = math.min(leftWrist.dy, rightWrist.dy) - hips.dy;
  return wristsBelowHips >= shoulderWidth * 0.15;
}

/// Cuốn tạ chỉ đếm khi người tập đang ĐỨNG THẲNG, thấy đủ vai, khuỷu, hông.
///
/// Trên video cuốn tạ thật (IMG_0967), toàn bộ rep thừa rơi vào lúc nghỉ:
/// người tập ngồi nghiêng trên ghế ở phía sau, quỳ quay lưng hoặc giãn cơ, tay
/// vẫn gập duỗi đủ để thành một rep. Cổng này đóng trong các tư thế đó:
///
///  - thiếu một trong hai vai, hai khuỷu hoặc hai hông -> đóng;
///  - trục vai -> hông lệch phương thẳng đứng quá [_curlTorsoTiltMax] độ, hoặc
///    vai không nằm trên hông -> đóng (cúi, quỳ gập, nằm);
///  - thấy gối mà đùi quá ngắn trong ảnh (gối gần ngang hông, tức đang ngồi)
///    -> đóng. Không thấy gối (khung chỉ tới hông) thì bỏ qua bước này.
bool _standingForCurl(Landmarks lm, double ml) {
  for (final t in const [
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
  ]) {
    if (lm.pt(t, minLikelihood: ml) == null) return false;
  }
  // Một khuỷu là đủ: quay nghiêng, tay phía xa khuất sau thân.
  if (lm.pt(PoseLandmarkType.leftElbow, minLikelihood: ml) == null &&
      lm.pt(PoseLandmarkType.rightElbow, minLikelihood: ml) == null) {
    return false;
  }
  final sh = lm.mid(
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      minLikelihood: ml)!;
  final hp = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml)!;
  final torso = hp.dy - sh.dy; // > 0: vai ở trên hông
  if (torso <= 0) return false;
  final tilt = math.atan2((hp.dx - sh.dx).abs(), torso) * 180 / math.pi;
  if (tilt > _curlTorsoTiltMax) return false;
  final knees = [
    lm.pt(PoseLandmarkType.leftKnee, minLikelihood: ml),
    lm.pt(PoseLandmarkType.rightKnee, minLikelihood: ml),
  ].whereType<Offset>().toList();
  if (knees.isEmpty) return true;
  final kneeY = knees.map((k) => k.dy).reduce((a, b) => a + b) / knees.length;
  final thigh = kneeY - hp.dy;
  // Gối cao hơn hông rõ rệt: không phải tư thế ngồi mà là ML Kit đặt sai gối
  // (Pexels 35075300 trên iOS/Android, người đứng cuốn tạ). Bỏ qua bước này.
  if (thigh < -torso * _curlKneeAboveHipNoise) return true;
  return thigh >= torso * _curlThighMin;
}

const _curlTorsoTiltMax = 25.0;
// Ngồi trước máy: đùi ngắn lại còn ≈ 0,2 thân trên ảnh; đứng ≈ 0,6–0,9.
// ML Kit đặt gối dao động 0–0,5 thân khi đứng cuốn tạ ở góc chéo (Pexels
// 35075300), nên mức cũ 0,5 đóng cổng giữa set (L-D62).
const _curlThighMin = 0.25;
const _curlKneeAboveHipNoise = 0.05;

/// Điều kiện thô của một frame trước khi áp dụng chống rung theo thời gian.
typedef CountGate = bool Function(Landmarks lm, double minLikelihood);

enum CountGateState { open, holding, closed }

/// Giữ cổng đếm mở trong một khoảng ngắn khi landmark chập chờn.
///
/// MLKit có thể làm cổ tay/gối nhảy sai 1-2 frame ngay ở đáy rep. Nếu coi một
/// frame đó là mất tư thế và hủy chu kỳ thì video thật gần như không còn rep.
/// Cổng vẫn tự đóng sau [grace], nên một quãng nghỉ dài không thể tiếp tục dùng
/// trạng thái chống tay cũ.
class CountGateLatch {
  CountGateLatch(this.grace);

  final Duration grace;
  Duration? _lastAllowedAt;

  CountGateState update(bool rawAllowed, Duration at) {
    if (rawAllowed) {
      _lastAllowedAt = at;
      return CountGateState.open;
    }
    final last = _lastAllowedAt;
    if (last == null || at < last) {
      _lastAllowedAt = null;
      return CountGateState.closed;
    }
    if (at - last <= grace) return CountGateState.holding;
    _lastAllowedAt = null;
    return CountGateState.closed;
  }

  void reset() => _lastAllowedAt = null;
}

class ExerciseProfile {
  const ExerciseProfile({
    required this.id,
    required this.name,
    required this.signal,
    required this.signalLabel,
    required this.repHi,
    required this.repLo,
    required this.minAmplitude,
    required this.orientation,
    required this.minLikelihood,
    required this.requiredLandmarks,
    this.combineArms = CombineArms.perArm,
    this.minPeriod = const Duration(milliseconds: 500),
    this.torsoAngleTolerance = 30,
    this.shoulderWidthFraction = const (min: 0.12, max: 0.42),
    this.bodySize,
    this.setupHint = '',
    this.smoothWindow = 5,
    this.smoothDuration,
    this.startFromTop = false,
    this.countGate,
    this.countGateGrace = Duration.zero,
    this.minRepsPerSet = 1,
  });

  final String id;

  /// Tên và câu hướng dẫn hiển thị: lấy từ `S` theo [id] thay vì lưu cứng ở đây,
  /// để đổi ngôn ngữ không phải dựng lại profile.
  final String name;
  final SignalFn signal;
  final String signalLabel;

  /// Cách gộp hai tay. Xem chú thích ở [CombineArms].
  final CombineArms combineArms;

  /// Khoảng cách tối thiểu giữa hai rep — chặn rep ma do pose giật.
  final Duration minPeriod;

  /// Ngưỡng MẶC ĐỊNH — xem README: phải hiệu chỉnh lại cho MediaPipe.
  final double repHi;
  final double repLo;
  final double minAmplitude;

  final BodyOrientation orientation;
  final double minLikelihood;
  final List<PoseLandmarkType> requiredLandmarks;

  /// Sai lệch cho phép của trục thân so với hướng yêu cầu (độ).
  final double torsoAngleTolerance;

  /// Bề rộng vai tính theo tỉ lệ cạnh ngắn của khung — dùng để chấm khoảng cách.
  final ({double min, double max}) shoulderWidthFraction;

  /// Số đo cỡ người (px) so với [shoulderWidthFraction]. Để trống thì là bề
  /// rộng vai, như mọi bài trước đây; cuốn tạ dùng [_curlBodySize].
  final double? Function(Landmarks lm, double minLikelihood)? bodySize;

  final String setupHint;

  /// Số khung của trung bình trượt. Cửa sổ tính theo KHUNG nên ở fps thấp nó
  /// dài ra theo thời gian: 5 khung ở 5 fps là 1 s, đủ san phẳng cả đỉnh rep.
  final int smoothWindow;

  /// Giới hạn thêm cửa sổ làm mượt theo thời gian (L-D41). Để trống thì chỉ
  /// dùng [smoothWindow]. Đặt thì cửa sổ là các mẫu trong khoảng này, nhưng
  /// vẫn không quá [smoothWindow] mẫu: máy ~15 fps giữ đúng 5 khung như cũ,
  /// còn ở 5 fps (replay CI, máy chậm) chỉ còn 2 khung nên không mất đỉnh rep.
  final Duration? smoothDuration;

  /// Xem [RepCounter.startFromTop].
  final bool startFromTop;

  /// Cổng tư thế riêng của bài.
  ///
  /// [countGateGrace] chỉ dùng cho bài đã đo được landmark chập chờn giữa rep.
  /// Kéo xà giữ mặc định bằng 0: lúc buông xà, tay gập rồi duỗi đủ tạo một rep
  /// ma nếu còn bất kỳ thời gian ân hạn nào.
  final CountGate? countGate;
  final Duration countGateGrace;

  /// Ngưỡng nhóm set cũ, giữ lại để tương thích cấu hình.
  ///
  /// Rep đã được engine xác nhận không còn bị trừ theo độ dài set; set chỉ dùng
  /// để nhóm lịch sử/nhịp tập. Giá trị mặc định vì vậy là 1.
  final int minRepsPerSet;
}

/// Góc gối hông–gối–cổ chân, từng chân (độ). Đứng ≈ 170–180°, squat song
/// song đùi ≈ 90°.
({double? left, double? right}) _kneeAngle(Landmarks lm, double ml) => (
      left: _angleAt(
        lm.pt(PoseLandmarkType.leftHip, minLikelihood: ml),
        lm.pt(PoseLandmarkType.leftKnee, minLikelihood: ml),
        lm.pt(PoseLandmarkType.leftAnkle, minLikelihood: ml),
      ),
      right: _angleAt(
        lm.pt(PoseLandmarkType.rightHip, minLikelihood: ml),
        lm.pt(PoseLandmarkType.rightKnee, minLikelihood: ml),
        lm.pt(PoseLandmarkType.rightAnkle, minLikelihood: ml),
      ),
    );

double? _meanY(Landmarks lm, List<PoseLandmarkType> types, double ml) {
  final ys = [
    for (final t in types) lm.pt(t, minLikelihood: ml)?.dy,
  ].whereType<double>().toList();
  return ys.isEmpty ? null : ys.reduce((a, b) => a + b) / ys.length;
}

/// Đứng trên hai chân: trên ảnh cổ chân dưới gối, gối dưới hông, và cổ chân
/// thấp hơn hông ít nhất nửa chiều dài thân (vai–hông).
///
/// Loại các tư thế ngồi bệt, nằm, quỳ — nơi gối cũng gập nhưng không phải
/// squat (plan 11, docs/implementation/11_EXERCISE_ENGINES.md). Ở đáy squat
/// sâu hông xuống ngang gối, nên cho phép gối cao hơn hông 0,1 thân.
bool _standingLegs(Landmarks lm, double ml) {
  final sh = lm.mid(
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      minLikelihood: ml);
  final hp = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml);
  if (sh == null || hp == null) return false;
  final torso = (sh - hp).distance;
  if (torso < 1e-3) return false;
  final kneeY = _meanY(
      lm, const [PoseLandmarkType.leftKnee, PoseLandmarkType.rightKnee], ml);
  final ankleY = _meanY(
      lm, const [PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle], ml);
  if (kneeY == null || ankleY == null) return false;
  return ankleY > kneeY &&
      kneeY > hp.dy - 0.1 * torso &&
      ankleY - hp.dy > 0.5 * torso;
}

/// Góc hông vai–hông–gối, từng bên (độ). Nằm gập gối ≈ 120–155°, đỉnh
/// gập bụng (crunch) ≈ 70–90°, ngồi dậy hẳn (sit-up) ≈ 50°.
({double? left, double? right}) _hipAngle(Landmarks lm, double ml) => (
      left: _angleAt(
        lm.pt(PoseLandmarkType.leftShoulder, minLikelihood: ml),
        lm.pt(PoseLandmarkType.leftHip, minLikelihood: ml),
        lm.pt(PoseLandmarkType.leftKnee, minLikelihood: ml),
      ),
      right: _angleAt(
        lm.pt(PoseLandmarkType.rightShoulder, minLikelihood: ml),
        lm.pt(PoseLandmarkType.rightHip, minLikelihood: ml),
        lm.pt(PoseLandmarkType.rightKnee, minLikelihood: ml),
      ),
    );

/// Nằm gập gối: gối gập dưới 110°, gối cao hơn hông trên ảnh, và cổ chân
/// không thấp hơn hông quá nửa thân (bàn chân đặt trên sàn ngang hông).
///
/// Loại đứng, squat, và ngồi duỗi chân lúc nghỉ (clip 8026878, 20–24 s: góc
/// hông 70–98° như đỉnh rep nhưng gối duỗi 140–158°).
bool _lyingKneesBent(Landmarks lm, double ml) {
  final sh = lm.mid(
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      minLikelihood: ml);
  final hp = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml);
  if (sh == null || hp == null) return false;
  final torso = (sh - hp).distance;
  if (torso < 1e-3) return false;
  final knees = _kneeAngle(lm, ml);
  final k = [knees.left, knees.right].whereType<double>().toList();
  if (k.isEmpty || k.reduce((a, b) => a + b) / k.length >= 110) return false;
  final kneeY = _meanY(
      lm, const [PoseLandmarkType.leftKnee, PoseLandmarkType.rightKnee], ml);
  if (kneeY == null || kneeY >= hp.dy) return false;
  final ankleY = _meanY(
      lm, const [PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle], ml);
  return ankleY == null || ankleY - hp.dy < 0.5 * torso;
}

/// Cổ tay thấp hơn vai bao nhiêu, tính theo chiều dài thân vai–hông, từng
/// bên. Tay buông ≈ +1,1, tay qua đầu ≈ −0,9.
///
/// Chia cho chiều dài thân chứ không cho bề rộng vai: lúc dang tay vai nhô
/// lên và co lại, còn đoạn vai–hông gần như không đổi.
({double? left, double? right}) _wristBelowShoulder(Landmarks lm, double ml) {
  final sh = lm.mid(
      PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder,
      minLikelihood: ml);
  final hp = lm.mid(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip,
      minLikelihood: ml);
  if (sh == null || hp == null) return (left: null, right: null);
  final torso = (sh - hp).distance;
  if (torso < 1e-3) return (left: null, right: null);
  double? one(PoseLandmarkType shoulder, PoseLandmarkType wrist) {
    final s = lm.pt(shoulder, minLikelihood: ml);
    final w = lm.pt(wrist, minLikelihood: ml);
    return s == null || w == null ? null : (w.dy - s.dy) / torso;
  }

  return (
    left: one(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftWrist),
    right: one(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightWrist),
  );
}

const _upperBody = [
  PoseLandmarkType.leftShoulder,
  PoseLandmarkType.rightShoulder,
  PoseLandmarkType.leftElbow,
  PoseLandmarkType.rightElbow,
  PoseLandmarkType.leftWrist,
  PoseLandmarkType.rightWrist,
];

const pushUp = ExerciseProfile(
  id: 'push_up',
  name: 'Hít đất',
  signal: _elbowAngle,
  signalLabel: 'góc khuỷu (độ)',
  repHi: 140,
  repLo: 100,
  minAmplitude: 40,
  // Quay TRUC DIEN (camera truoc, dat thap): thân người trong ẢNH gần như thẳng
  // đứng — vai ở trên, hông ở dưới — dù ngoài đời thân nằm ngang.
  //
  // Đo trên 7 video thật: trục thân 75–88° so với phương ngang. Với
  // `horizontal` + dung sai 30°, chỉ 0.0–3.4% frame vượt qua được kiểm tra
  // hướng, nên `PlacementStatus.ready` gần như không bao giờ đạt và app KHÔNG
  // đếm được rep nào. Với `vertical`: 85.7–99.8% frame đạt.
  orientation: BodyOrientation.vertical,
  minLikelihood: 0.4,
  combineArms: CombineArms.mean,
  minPeriod: Duration(milliseconds: 700),
  requiredLandmarks: [
    ..._upperBody,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip
  ],
  shoulderWidthFraction: (min: 0.20, max: 0.65),
  countGate: _handsInPushUpSupport,
  countGateGrace: Duration(seconds: 2),
  setupHint:
      'Đặt máy thấp trước mặt, chống tay sao cho khung xương trùng với mẫu.',
);

const dumbbellCurl = ExerciseProfile(
  id: 'curl',
  name: 'Cuốn tạ đơn',
  signal: _curlForearmTilt,
  signalLabel: 'độ cao cổ tay',
  // Thang cánh tay trên (L-D62). Đỉnh rep thật trên ML Kit ≥ 0,25 (trừ 2 rep
  // nông của owner); đứng dậy/ngồi xuống với hai tay nhấc đều 0,21–0,22
  // (273,6 s, Android) và cú vung đặt tạ 682 s ≤ 0,17. Biên ở 0,22 còn mỏng.
  repHi: 0.22,
  repLo: -0.40,
  minAmplitude: 0.50,
  orientation: BodyOrientation.vertical,
  minLikelihood: 0.5,
  // Hông vào danh sách (cổng đứng thẳng cần hông): 8 điểm, thiếu tối đa 2 —
  // đủ cho khuỷu và cổ tay phía xa khuất khi quay nghiêng.
  requiredLandmarks: [
    ..._upperBody,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
  ],
  bodySize: _curlBodySize,
  // Áp lên [_curlBodySize]. Video cuốn tạ thật (IMG_0967): trong set vai chiếm 39–50% cạnh ngắn
  // (bách phân vị 5–95), vượt mức 42% mặc định nên set 3–4 kẹt `tooNear`.
  // Mức dưới 0.25: lúc nghỉ người tập đứng xa phía sau (vai 16–23%) vẫn qua
  // được placement và tạo rep thừa (phơi khăn, đi lại).
  shoulderWidthFraction: (min: 0.25, max: 0.55),
  // Mỗi tay đếm riêng nên đây là khoảng cách giữa hai rep CÙNG một tay. Một
  // rep cuốn tạ (lên + xuống) không dưới ~1,5 s; trên ba clip đo, rep thật
  // cùng tay cách nhau ≥ 3 s. Mức 0,5 s mặc định để lọt rep thừa khi pose
  // tráo hai tay ở góc chéo (Pexels 35075300, 34,8 s: 1,2 s sau rep trước).
  minPeriod: Duration(milliseconds: 1500),
  countGate: _standingForCurl,
  countGateGrace: Duration(seconds: 1),
  // Đỉnh cuốn tạ chỉ dài 0,4–0,6 s. 150 ms: 1 mẫu ở 5 fps (CI replay), 2–3
  // khung ở 15 fps. 350 ms (2 mẫu ở 5 fps) san đỉnh ngắn của ML Kit và sót rep
  // cuối set 4 (L-D62).
  smoothDuration: Duration(milliseconds: 150),
  setupHint: 'Đứng thẳng, thấy rõ vai và hai cẳng tay trong khung.',
);

const overheadExtension = ExerciseProfile(
  id: 'overhead_extension',
  name: 'Duỗi tay sau qua đầu',
  signal: _wristAboveNose,
  signalLabel: 'cổ tay trên mũi',
  repHi: 0.85,
  repLo: 0.60,
  minAmplitude: 0.30,
  orientation: BodyOrientation.vertical,
  minLikelihood: 0.5,
  requiredLandmarks: [..._upperBody, PoseLandmarkType.nose],
  setupHint: 'Chừa khoảng trống phía trên đầu để thấy tạ khi duỗi thẳng tay.',
);

/// Kéo xà — quay trực diện hoặc từ sau lưng, máy đặt xa thấy cả xà.
///
/// Thông số chọn trên hai video thật trong `pull_up/`, xem docs/PULL_UP.md.
/// Góc khuỷu: treo ~175°, đỉnh ~30-60°. Với hi 140 / lo 90, cửa sổ 2, cổng
/// [_handsAtBarLevel] và [startFromTop]: video trực diện đếm đúng 47/47 rep ở
/// cả 5, 7.5 và 15 fps, không rep ma nào lúc lên/xuống xà.
///
/// Tín hiệu "mũi ngang cổ tay" (đúng định nghĩa cằm qua xà) đã thử và thua xa:
/// chia cho bề rộng vai, mà lúc treo vai co giãn nên sai 20+ rep.
const pullUp = ExerciseProfile(
  id: 'pull_up',
  name: 'Kéo xà',
  signal: _elbowAngle,
  signalLabel: 'góc khuỷu (độ)',
  repHi: 140,
  repLo: 90,
  minAmplitude: 40,
  orientation: BodyOrientation.vertical,
  minLikelihood: 0.4,
  combineArms: CombineArms.mean,
  minPeriod: Duration(milliseconds: 800),
  requiredLandmarks: _upperBody,
  // Máy phải đặt xa để thấy cả xà: trên video thật vai chỉ chiếm 12–16%
  // cạnh ngắn, dưới mức tối thiểu 0.12 mặc định ở rìa.
  shoulderWidthFraction: (min: 0.06, max: 0.45),
  smoothWindow: 2,
  startFromTop: true,
  countGate: _handsAtBarLevel,
  minRepsPerSet: 1,
  setupHint: 'Đặt máy cách xà 2–3 m, thấy cả xà và hai bàn tay khi treo.',
);

/// Squat — plan 11 PR C (docs/implementation/11_EXERCISE_ENGINES.md).
///
/// Đo trên 5 clip Pexels (MediaPipe, test/fixtures/squat_pexels_*.json):
/// đứng 170–179°, đáy squat 70–135°. Clip quay chính diện cho góc gối 2D
/// nông (đáy 128–138°) vì đùi chĩa về phía máy, nên `repLo` đặt 140 chứ không
/// phải 90–110: ngưỡng sâu hơn bỏ sót gần hết rep ở góc chính diện.
///
/// Quay nghiêng thì hai vai chồng lên nhau (bề rộng vai 3–5% cạnh ngắn), nên
/// mức "quá xa" theo vai phải để 0. Thân đổ về trước tới 38° so với phương
/// ngang ở đáy squat, nên dung sai trục thân là 60°.
///
/// Chưa mở ở bản store: chỉ hiện khi build với ENABLE_ALL_EXERCISES.
const squat = ExerciseProfile(
  id: 'squat',
  name: 'Squat',
  signal: _kneeAngle,
  signalLabel: 'góc gối (độ)',
  repHi: 160,
  repLo: 140,
  minAmplitude: 30,
  orientation: BodyOrientation.vertical,
  minLikelihood: 0.5,
  combineArms: CombineArms.mean,
  minPeriod: Duration(milliseconds: 900),
  requiredLandmarks: [
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
    PoseLandmarkType.leftKnee,
    PoseLandmarkType.rightKnee,
    PoseLandmarkType.leftAnkle,
    PoseLandmarkType.rightAnkle,
  ],
  torsoAngleTolerance: 60,
  shoulderWidthFraction: (min: 0.0, max: 0.60),
  countGate: _standingLegs,
  countGateGrace: Duration(seconds: 1),
  smoothDuration: Duration(milliseconds: 350),
  setupHint: 'Đặt máy ngang hông, cách 2–3 m, thấy trọn người từ đầu tới chân.',
);

/// Gập bụng — plan 11 PR C (docs/implementation/11_EXERCISE_ENGINES.md).
///
/// Cả ba clip Pexels đều là crunch (vai nhấc lên, lưng dưới nằm yên), nên
/// ngưỡng đặt theo crunch: nằm 120–132°, đỉnh 72–88° trên clip 8026878. Ngồi
/// dậy hẳn (≈ 50°) cũng qua được các ngưỡng này.
///
/// Thân người đi từ nằm ngang tới gần đứng, nên tắt kiểm tra trục thân (dung
/// sai 90°). Quay nghiêng nên bỏ mức "quá xa" theo vai. `startFromTop`: chỉ
/// đếm sau khi đã thấy tư thế nằm.
///
/// Chưa mở ở bản store: chỉ hiện khi build với ENABLE_ALL_EXERCISES.
const situp = ExerciseProfile(
  id: 'situp',
  name: 'Gập bụng',
  signal: _hipAngle,
  signalLabel: 'góc hông (độ)',
  repHi: 110,
  repLo: 90,
  minAmplitude: 20,
  orientation: BodyOrientation.horizontal,
  minLikelihood: 0.5,
  combineArms: CombineArms.mean,
  minPeriod: Duration(milliseconds: 900),
  requiredLandmarks: [
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
    PoseLandmarkType.leftKnee,
    PoseLandmarkType.rightKnee,
  ],
  torsoAngleTolerance: 90,
  shoulderWidthFraction: (min: 0.0, max: 0.60),
  countGate: _lyingKneesBent,
  countGateGrace: Duration(seconds: 1),
  smoothDuration: Duration(milliseconds: 350),
  startFromTop: true,
  setupHint:
      'Nằm nghiêng so với máy, cách 1,5–2 m, thấy trọn người từ đầu tới chân.',
);

/// Bật nhảy dang tay — plan 11 PR C (docs/implementation/11_EXERCISE_ENGINES.md).
///
/// Đếm theo tay: buông xuống (tín hiệu cao) → qua đầu (thấp) → buông xuống.
/// Clip Pexels 5025960 quay chậm (≈ 2,1 s một rep); nén thời gian còn 1,05 s
/// một rep vẫn đếm đủ ở 5 fps, tới 0,84 s thì sót 1/10. Vì vậy làm mượt rất
/// ngắn (0,2 s, 2 khung) và `minPeriod` 450 ms.
///
/// Không bắt buộc khuỷu tay: lúc tay qua đầu cổ tay ra ngoài khung hướng dẫn,
/// 2/10 điểm vẫn dưới mức 35%. `startFromTop`: chỉ đếm sau khi thấy tay buông.
///
/// Chưa mở ở bản store: chỉ hiện khi build với ENABLE_ALL_EXERCISES.
const jumpingJack = ExerciseProfile(
  id: 'jumping_jack',
  name: 'Bật nhảy dang tay',
  signal: _wristBelowShoulder,
  signalLabel: 'cổ tay dưới vai (thân)',
  repHi: 0.5,
  repLo: -0.4,
  minAmplitude: 0.8,
  orientation: BodyOrientation.vertical,
  minLikelihood: 0.5,
  combineArms: CombineArms.mean,
  minPeriod: Duration(milliseconds: 450),
  requiredLandmarks: [
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftWrist,
    PoseLandmarkType.rightWrist,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
    PoseLandmarkType.leftKnee,
    PoseLandmarkType.rightKnee,
    PoseLandmarkType.leftAnkle,
    PoseLandmarkType.rightAnkle,
  ],
  shoulderWidthFraction: (min: 0.08, max: 0.50),
  countGate: _standingLegs,
  countGateGrace: Duration(seconds: 1),
  smoothWindow: 2,
  smoothDuration: Duration(milliseconds: 200),
  startFromTop: true,
  setupHint: 'Đứng đối diện máy, cách 2,5–3 m, máy ngang ngực, chừa khoảng '
      'trống trên đầu và thấy trọn người.',
);

const allExercises = [
  pushUp,
  pullUp,
  dumbbellCurl,
  overheadExtension,
  squat,
  situp,
  jumpingJack,
];

/// Tên và câu hướng dẫn theo ngôn ngữ.
///
/// Tra theo `id` chứ không lưu trong profile, để đổi ngôn ngữ không cần dựng lại
/// profile — và để bản ghi cũ trong lịch sử (chỉ lưu `exerciseId`) vẫn hiển thị
/// đúng ngôn ngữ đang chọn.
String exerciseNameFor(String id, S s) => switch (id) {
      'push_up' => s.pushUpName,
      'pull_up' => s.pullUpName,
      'curl' => s.curlName,
      'overhead_extension' => s.overheadName,
      'squat' => s.squatName,
      'situp' => s.situpName,
      'jumping_jack' => s.jumpingJackName,
      _ => id,
    };

String exerciseHintFor(String id, S s) => switch (id) {
      'push_up' => s.pushUpSetupHint,
      'pull_up' => s.pullUpSetupHint,
      'curl' => s.curlSetupHint,
      'overhead_extension' => s.overheadSetupHint,
      'squat' => s.squatSetupHint,
      'situp' => s.situpSetupHint,
      'jumping_jack' => s.jumpingJackSetupHint,
      _ => '',
    };

extension ExerciseL10n on ExerciseProfile {
  String localizedName(S s) => exerciseNameFor(id, s);
  String localizedHint(S s) => exerciseHintFor(id, s);
}
