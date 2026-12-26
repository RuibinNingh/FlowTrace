/// 一个弹簧：当前值朝目标走，刚度 [k]、阻尼 [c]。水滴的位置和大小用它。
class Spring {
  Spring(this.k, this.c);

  /// 水滴走多快：时间按这个倍数过，手感不变，只是更利落。
  static const pace = 1.7;
  final double k, c;
  double at = 0, speed = 0, to = 0;
  void step(double dt) {
    speed += (k * (to - at) - c * speed) * dt;
    at += speed * dt;
  }

  void settle(double value) {
    at = to = value;
    speed = 0;
  }

  bool still([double near = .1]) => (to - at).abs() < near && speed.abs() < 2;
}
