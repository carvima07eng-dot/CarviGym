part of 'exercise_rig_3d.dart';

abstract final class _Equipment3D {
  static void addProps(
    List<MeshFace3D> out, {
    required ExerciseAnimationType type,
    required SkeletonPose3D pose,
    required double rep,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    switch (type.equipment) {
      case ExerciseEquipment.barbell:
        _addBarbell(out, pose.leftHand, pose.rightHand, accentColor, secondaryAccent);
      case ExerciseEquipment.benchBarbell:
        if (type == ExerciseAnimationType.hipThrust) {
          _addTransverseHipThrustBench(out, accentColor: secondaryAccent);
        } else {
          _addGymBench(out, accentColor: secondaryAccent, withRackStanchions: true);
        }
        _addBarbell(out, pose.leftHand, pose.rightHand, accentColor, secondaryAccent);
      case ExerciseEquipment.dumbbells:
        if (type == ExerciseAnimationType.calfRaise) {
          ExerciseRig3D._addBox(
            out,
            center: const Vec3(0, ExerciseRig3D.floorY + 0.033, 0.10),
            halfExtents: const Vec3(0.32, 0.033, 0.12),
            color: ExerciseRig3D._steelFrameColor,
            metallic: 0.55,
            roughness: 0.28,
            capBottom: false,
          );
          // Non-slip rubber tread strip on top of calf block (top dead-flush at -0.930 == toeY - 0.036).
          ExerciseRig3D._addBox(
            out,
            center: const Vec3(0, ExerciseRig3D.floorY + 0.068, 0.10),
            halfExtents: const Vec3(0.30, 0.002, 0.105),
            color: ExerciseRig3D._rubberColor,
            metallic: 0.12,
            roughness: 0.78,
            capBottom: false,
          );
        }
        final lAxis = _dumbbellAxis(type);
        final rAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, lAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, rAxis, accentColor);
      case ExerciseEquipment.pullUpRig:
        _addPullUpRig(out, accentColor: accentColor);
      case ExerciseEquipment.bench:
        if (type == ExerciseAnimationType.legExtension) {
          _addLegExtensionMachine(
            out,
            pose: pose,
            accentColor: accentColor,
            secondaryAccent: secondaryAccent,
          );
        } else {
          _addGymBench(out, accentColor: secondaryAccent, withRackStanchions: false);
          _addLegCurlRoller(out, pose: pose, accentColor: accentColor);
        }
      case ExerciseEquipment.bodyweight:
        _addExerciseMat(out, accentColor: accentColor);
      case ExerciseEquipment.inclineBenchDumbbells:
        _addInclineBench(out, accentColor: secondaryAccent);
        final incAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, incAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, incAxis, accentColor);
      case ExerciseEquipment.benchDumbbells:
        _addCompactElevationBench(out, accentColor: secondaryAccent);
        final bAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, bAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, bAxis, accentColor);
      case ExerciseEquipment.cableMachine:
        _addCableMachine(
          out,
          type: type,
          pose: pose,
          rep: rep,
          accentColor: accentColor,
          secondaryAccent: secondaryAccent,
        );
      case ExerciseEquipment.dipStation:
        _addDipStation(out, accentColor: accentColor);
    }
  }

  /// Singularity-free anatomical dumbbell grip axis per movement plane.
  static Vec3 _dumbbellAxis(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.bicepCurl ||
        ExerciseAnimationType.tricepExtension ||
        ExerciseAnimationType.inclineBenchPress =>
          Vec3.unitX,
        _ => Vec3.unitZ,
      };

  /// Flagship 3D Olympic Barbell: knurl grip bands, 50mm chrome sleeve flanges, lockjaw collars,
  /// dual-tone IWF bumper stripes (20kg + 10kg), and chrome plate hub discs!
  static void _addBarbell(
    List<MeshFace3D> out,
    Vec3 leftHand,
    Vec3 rightHand,
    Color accentColor,
    Color secondaryAccent,
  ) {
    final center = leftHand.lerp(rightHand, 0.5);
    var axis = (leftHand - rightHand).normalized();
    if (axis.lengthSquared < 0.2) axis = Vec3.unitX;
    final halfSpan = math.max(leftHand.distanceTo(rightHand) * 0.5 + 0.34, 0.74);
    final pA = center - axis * halfSpan;
    final pB = center + axis * halfSpan;

    // 6-segment chrome shaft with darker knurl grip zones (segments 1 & 4) for Z-sort + realism.
    const barSegments = 6;
    for (var i = 0; i < barSegments; i++) {
      final isKnurl = i == 1 || i == 4;
      ExerciseRig3D._addCylinder(
        out,
        pA.lerp(pB, i / barSegments),
        pA.lerp(pB, (i + 1) / barSegments),
        radius: 0.018,
        segments: 6,
        color: isKnurl ? ExerciseRig3D._knurlColor : ExerciseRig3D._chromeColor,
        metallic: isKnurl ? 0.52 : 0.90,
        roughness: isKnurl ? 0.46 : 0.12,
      );
    }

    for (final sign in const [-1.0, 1.0]) {
      final dir = axis * sign;
      final flangePos = center + dir * (halfSpan - 0.235);
      final platePos1 = center + dir * (halfSpan - 0.180);
      final platePos2 = center + dir * (halfSpan - 0.105);
      final collarPos = center + dir * (halfSpan - 0.048);

      // 50mm machined chrome sleeve flange.
      ExerciseRig3D._addCylinder(
        out,
        flangePos - dir * 0.014,
        flangePos + dir * 0.014,
        radius: 0.038,
        segments: 6,
        color: ExerciseRig3D._chromeColor,
        metallic: 0.92,
        roughness: 0.12,
        capEnds: true,
      );

      // Primary 20kg dark bumper plate.
      ExerciseRig3D._addCylinder(
        out,
        platePos1 - dir * 0.030,
        platePos1 + dir * 0.030,
        radius: 0.168,
        segments: 8,
        color: ExerciseRig3D._bumperColor,
        metallic: 0.28,
        roughness: 0.42,
        capEnds: true,
      );
      // Glowing IWF accent bumper stripe around 20kg plate.
      ExerciseRig3D._addCylinder(
        out,
        platePos1 - dir * 0.008,
        platePos1 + dir * 0.008,
        radius: 0.172,
        segments: 8,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.68,
        metallic: 0.55,
        roughness: 0.18,
      );

      // Secondary 10kg bumper plate + dual-tone IWF stripe.
      ExerciseRig3D._addCylinder(
        out,
        platePos2 - dir * 0.022,
        platePos2 + dir * 0.022,
        radius: 0.132,
        segments: 8,
        color: const Color(0xFF24283D),
        metallic: 0.36,
        roughness: 0.34,
        capEnds: true,
      );
      ExerciseRig3D._addCylinder(
        out,
        platePos2 - dir * 0.006,
        platePos2 + dir * 0.006,
        radius: 0.136,
        segments: 8,
        color: secondaryAccent,
        emissiveColor: secondaryAccent,
        emissiveIntensity: 0.45,
        metallic: 0.48,
        roughness: 0.22,
      );

      // Chrome plate hub disc + lockjaw chrome collar.
      ExerciseRig3D._addCylinder(
        out,
        platePos2 + dir * 0.021,
        platePos2 + dir * 0.029,
        radius: 0.052,
        segments: 6,
        color: ExerciseRig3D._chromeColor,
        metallic: 0.92,
        roughness: 0.12,
        capEnds: true,
      );
      ExerciseRig3D._addCylinder(
        out,
        collarPos - dir * 0.015,
        collarPos + dir * 0.015,
        radius: 0.035,
        segments: 6,
        color: ExerciseRig3D._chromeColor,
        metallic: 0.90,
        roughness: 0.14,
        capEnds: true,
      );
    }
  }

  /// Flagship 3D Hex Dumbbell with knurled chrome handle, chamfered bevels & glowing emblem cap.
  static void _addHexDumbbell(
    List<MeshFace3D> out,
    Vec3 handPos,
    Vec3 axis,
    Color accentColor,
  ) {
    final dir = axis.normalized();
    // Knurled chrome handle.
    ExerciseRig3D._addCylinder(
      out,
      handPos - dir * 0.095,
      handPos + dir * 0.095,
      radius: 0.017,
      segments: 6,
      color: ExerciseRig3D._chromeColor,
      metallic: 0.88,
      roughness: 0.16,
    );
    // Twin chamfered hexagonal weight bells + neon outer emblem.
    for (final sign in const [-1.0, 1.0]) {
      final d = dir * sign;
      final bellInner = handPos + d * 0.068;
      final bellOuter = handPos + d * 0.136;
      final bevelTip = handPos + d * 0.150;

      // Main hex body.
      ExerciseRig3D._addCylinder(
        out,
        bellInner,
        bellOuter,
        radius: 0.072,
        segments: 6,
        color: ExerciseRig3D._bumperColor,
        metallic: 0.36,
        roughness: 0.34,
        capEnds: true,
      );
      // Chamfered outer hex bevel taper.
      ExerciseRig3D._addTaperedFrustum(
        out,
        bellOuter,
        bevelTip,
        rA: 0.072,
        rB: 0.052,
        segments: 6,
        color: const Color(0xFF252A40),
        metallic: 0.45,
        roughness: 0.28,
        capB: true,
      );
      // Glowing neon center emblem plate.
      ExerciseRig3D._addCylinder(
        out,
        bevelTip - d * 0.002,
        bevelTip + d * 0.005,
        radius: 0.038,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// Flagship 3D Flat Gym Bench (`ExerciseRig3D.benchTopY = -0.48`): Z-subdivided beveled leather pad
  /// with culled internal walls, rubber foot caps, diagonal steel gussets & optional J-cup rack stanchions!
  static void _addGymBench(
    List<MeshFace3D> out, {
    required Color accentColor,
    bool withRackStanchions = false,
  }) {
    const topY = ExerciseRig3D.benchTopY;
    const padHalfZ = 0.58;
    const padSegs = 8;
    const segHalfZ = padHalfZ / padSegs;

    // Subdivided beveled leather bench pad + neon sub-rails (culling 34+ hidden internal divider walls!).
    for (var i = 0; i < padSegs; i++) {
      final cz = -padHalfZ + (i + 0.5) * (2.0 * segHalfZ);
      final isBack = i == 0;
      final isFront = i == padSegs - 1;

      // Upper beveled leather cushion top.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, topY - 0.012, cz),
        halfExtents: const Vec3(0.162, 0.012, segHalfZ),
        color: const Color(0xFF22253B),
        metallic: 0.20,
        roughness: 0.40,
        capFront: isFront,
        capBack: isBack,
        capBottom: false,
      );
      // Main leather pad chassis.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, topY - 0.048, cz),
        halfExtents: const Vec3(0.175, 0.024, segHalfZ),
        color: ExerciseRig3D._benchPadColor,
        metallic: 0.18,
        roughness: 0.46,
        capFront: isFront,
        capBack: isBack,
        capTop: false,
      );
      // Glowing neon sub-rail strip.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, topY - 0.078, cz),
        halfExtents: const Vec3(0.155, 0.007, segHalfZ * 0.96),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.42,
        metallic: 0.55,
        roughness: 0.22,
        capFront: isFront,
        capBack: isBack,
        capTop: false,
      );
    }

    // Front & rear steel support legs, stabilizer bars, rubber foot caps & diagonal gussets.
    const legTopY = topY - 0.084;
    const legH = (legTopY - ExerciseRig3D.floorY) * 0.5;
    const legCenterY = ExerciseRig3D.floorY + legH;
    for (final zPos in const [-0.42, 0.42]) {
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, legCenterY, zPos),
        halfExtents: const Vec3(0.034, legH, 0.034),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      // Grounded stabilizer cross-bar.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.020, zPos),
        halfExtents: const Vec3(0.22, 0.020, 0.036),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
      // Dark non-slip rubber foot caps on both ends.
      for (final xSign in const [-1.0, 1.0]) {
        ExerciseRig3D._addBox(
          out,
          center: Vec3(xSign * 0.24, ExerciseRig3D.floorY + 0.022, zPos),
          halfExtents: const Vec3(0.024, 0.022, 0.042),
          color: ExerciseRig3D._rubberColor,
          metallic: 0.14,
          roughness: 0.78,
          capBottom: false,
        );
      }
      // Diagonal steel gusset bracing upright to lower spine rail.
      final gussetZ = zPos > 0 ? zPos - 0.14 : zPos + 0.14;
      ExerciseRig3D._addCylinder(
        out,
        Vec3(0, legTopY - 0.04, zPos),
        Vec3(0, ExerciseRig3D.floorY + 0.14, gussetZ),
        radius: 0.018,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
      );
    }

    // Subdivided lower spine steel rail (internal Z walls culled).
    const spineSegs = 4;
    const spineHalfZ = 0.42;
    const spineStep = spineHalfZ / spineSegs;
    for (var i = 0; i < spineSegs; i++) {
      final cz = -spineHalfZ + (i + 0.5) * (2.0 * spineStep);
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.14, cz),
        halfExtents: const Vec3(0.024, 0.024, spineStep),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
        capFront: i == spineSegs - 1,
        capBack: i == 0,
      );
    }

    // Dedicated bench-press J-cup rack stanchions at z = -0.46 (zero torso/chest occlusion!).
    if (withRackStanchions) {
      const rackZ = -0.46;
      const rackTopY = topY + 0.42;
      const rackH = (rackTopY - ExerciseRig3D.floorY) * 0.5;
      const rackMidY = ExerciseRig3D.floorY + rackH;
      for (final xSign in const [-1.0, 1.0]) {
        final rx = xSign * 0.46;
        // Slim dark steel stanchion upright.
        ExerciseRig3D._addBox(
          out,
          center: Vec3(rx, rackMidY, rackZ),
          halfExtents: const Vec3(0.024, rackH, 0.024),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.72,
          roughness: 0.24,
          capBottom: false,
        );
        // Grounded cross-tie arm from bench rear stabilizer to rack base.
        ExerciseRig3D._addBox(
          out,
          center: Vec3(xSign * 0.34, ExerciseRig3D.floorY + 0.020, rackZ),
          halfExtents: const Vec3(0.14, 0.018, 0.026),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.68,
          roughness: 0.26,
          capBottom: false,
        );
        // Chrome J-cup barbell cradle + neon accent cap.
        ExerciseRig3D._addBox(
          out,
          center: Vec3(rx, rackTopY - 0.04, rackZ + 0.038),
          halfExtents: const Vec3(0.026, 0.024, 0.024),
          color: ExerciseRig3D._chromeColor,
          metallic: 0.88,
          roughness: 0.16,
        );
        ExerciseRig3D._addBox(
          out,
          center: Vec3(rx, rackTopY + 0.012, rackZ),
          halfExtents: const Vec3(0.028, 0.010, 0.028),
          color: accentColor,
          emissiveColor: accentColor,
          emissiveIntensity: 0.55,
          metallic: 0.60,
          roughness: 0.18,
          capBottom: false,
        );
      }
    }
  }

  /// Dedicated Seated Leg Extension Machine: seat ends cleanly at `z = +0.34` behind knees
  /// (`+0.40`), angled backrest at `z = -0.18`, side grip handles, and animated shin roller lever!
  static void _addLegExtensionMachine(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    const seatTopY = ExerciseRig3D.benchTopY;
    const seatStartZ = -0.14;
    const seatEndZ = 0.34;
    const seatSegs = 4;
    const segLen = (seatEndZ - seatStartZ) / seatSegs;

    // Subdivided seat pad ending cleanly at z = +0.34 (zero shin clip!).
    for (var i = 0; i < seatSegs; i++) {
      final cz = seatStartZ + (i + 0.5) * segLen;
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, seatTopY - 0.038, cz),
        halfExtents: Vec3(0.185, 0.038, segLen * 0.5),
        color: ExerciseRig3D._benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capFront: i == seatSegs - 1,
        capBack: i == 0,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, seatTopY - 0.080, cz),
        halfExtents: Vec3(0.165, 0.007, segLen * 0.48),
        color: secondaryAccent,
        emissiveColor: secondaryAccent,
        emissiveIntensity: 0.42,
        metallic: 0.55,
        roughness: 0.22,
        capFront: i == seatSegs - 1,
        capBack: i == 0,
        capTop: false,
      );
    }

    // Angled backrest pad flush behind seated torso (front face z = -0.196..-0.271, zero back clipping)
    // plus angled steel spine strut anchoring it cleanly to the rear frame.
    const backBot = Vec3(0, seatTopY + 0.02, -0.23);
    const backTop = Vec3(0, seatTopY + 0.62, -0.305);
    ExerciseRig3D._addOrientedPad(
      out,
      a: backBot,
      b: backTop,
      halfWidth: 0.165,
      halfThick: 0.034,
      color: ExerciseRig3D._benchPadColor,
      metallic: 0.18,
      roughness: 0.44,
    );
    ExerciseRig3D._addCylinder(
      out,
      const Vec3(0, seatTopY - 0.06, -0.20),
      const Vec3(0, seatTopY + 0.34, -0.31),
      radius: 0.022,
      segments: 4,
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.70,
      roughness: 0.24,
    );

    // Steel base pedestal + stabilizer legs + rubber foot caps.
    const legH = (seatTopY - 0.084 - ExerciseRig3D.floorY) * 0.5;
    const legMidY = ExerciseRig3D.floorY + legH;
    for (final zPos in const [-0.20, 0.24]) {
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, legMidY, zPos),
        halfExtents: const Vec3(0.036, legH, 0.036),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.020, zPos),
        halfExtents: const Vec3(0.24, 0.020, 0.038),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, ExerciseRig3D.floorY + 0.12, 0.02),
      halfExtents: const Vec3(0.026, 0.026, 0.22),
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.68,
      roughness: 0.24,
    );

    // Side stability grip handles at (±0.24, ExerciseRig3D.benchTopY + 0.08, 0.04).
    for (final xSign in const [-1.0, 1.0]) {
      final hx = xSign * 0.24;
      ExerciseRig3D._addCylinder(
        out,
        Vec3(xSign * 0.17, seatTopY - 0.04, 0.04),
        Vec3(hx, seatTopY + 0.08, 0.04),
        radius: 0.015,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      ExerciseRig3D._addCylinder(
        out,
        Vec3(hx, seatTopY + 0.08, -0.04),
        Vec3(hx, seatTopY + 0.08, 0.12),
        radius: 0.019,
        segments: 6,
        color: ExerciseRig3D._rubberColor,
        metallic: 0.14,
        roughness: 0.78,
        capEnds: true,
      );
    }

    // Animated coaxial-pivot shin lever arm (0% stretch!) + foam roller flush against anterior shins.
    final kneeMid = pose.leftKnee.lerp(pose.rightKnee, 0.5);
    final ankleMid = pose.leftAnkle.lerp(pose.rightAnkle, 0.5);
    final shinDir = (ankleMid - kneeMid).normalized();
    // -unitX × (0, sin(e), cos(e)) = (0, cos(e), -sin(e)) -> strictly anterior (+Y/+Z) across full ROM.
    final frontOfShin = (-Vec3.unitX.cross(shinDir)).normalized();
    final rollerCenter = ankleMid - shinDir * 0.04 + frontOfShin * 0.086;

    for (final xSign in const [-1.0, 1.0]) {
      final px = xSign * 0.20;
      final camPivot = Vec3(px, kneeMid.y, kneeMid.z);
      // Steel cam mount connecting seat edge to coaxial knee pivot.
      ExerciseRig3D._addCylinder(
        out,
        Vec3(px, seatTopY - 0.06, 0.34),
        camPivot,
        radius: 0.018,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      // Rigid constant-length chrome lever arm from knee pivot to shin roller.
      ExerciseRig3D._addCylinder(
        out,
        camPivot,
        Vec3(px, rollerCenter.y, rollerCenter.z),
        radius: 0.016,
        segments: 4,
        color: ExerciseRig3D._chromeColor,
        metallic: 0.88,
        roughness: 0.16,
      );
    }
    // Cushioned foam shin roller + neon end-caps.
    ExerciseRig3D._addCylinder(
      out,
      rollerCenter - const Vec3(0.21, 0, 0),
      rollerCenter + const Vec3(0.21, 0, 0),
      radius: 0.044,
      segments: 6,
      color: ExerciseRig3D._rubberColor,
      metallic: 0.16,
      roughness: 0.68,
      capEnds: true,
    );
    for (final xSign in const [-1.0, 1.0]) {
      ExerciseRig3D._addCylinder(
        out,
        rollerCenter + Vec3(xSign * 0.205, 0, 0),
        rollerCenter + Vec3(xSign * 0.220, 0, 0),
        radius: 0.046,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// Animated pivoting ankle roller pad & front handles for Lying Leg Curl.
  static void _addLegCurlRoller(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required Color accentColor,
  }) {
    // Front stability grip handles at (±0.20, ExerciseRig3D.benchTopY - 0.04, 0.54).
    for (final xSign in const [-1.0, 1.0]) {
      ExerciseRig3D._addCylinder(
        out,
        Vec3(xSign * 0.15, ExerciseRig3D.benchTopY - 0.04, 0.54),
        Vec3(xSign * 0.24, ExerciseRig3D.benchTopY - 0.04, 0.54),
        radius: 0.018,
        segments: 6,
        color: ExerciseRig3D._rubberColor,
        metallic: 0.16,
        roughness: 0.76,
        capEnds: true,
      );
    }

    final kneeMid = pose.leftKnee.lerp(pose.rightKnee, 0.5);
    final ankleMid = pose.leftAnkle.lerp(pose.rightAnkle, 0.5);
    final shinDir = (ankleMid - kneeMid).normalized();
    // unitX × (0, sin(c), -cos(c)) = (0, cos(c), sin(c)) -> continuous Achilles/posterior normal
    // across the entire 0.08..2.18 rad curl sweep (zero 180° flip past vertical!).
    final backDir = Vec3.unitX.cross(shinDir).normalized();
    final rollerCenter = ankleMid - shinDir * 0.03 + backDir * 0.084;

    for (final xSign in const [-1.0, 1.0]) {
      final px = xSign * 0.20;
      final camPivot = Vec3(px, kneeMid.y, kneeMid.z);
      // Steel cam mount from bench side to coaxial knee pivot.
      ExerciseRig3D._addCylinder(
        out,
        Vec3(px, ExerciseRig3D.benchTopY - 0.05, -0.58),
        camPivot,
        radius: 0.017,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      // Rigid constant-length chrome lever arm from knee pivot to ankle roller.
      ExerciseRig3D._addCylinder(
        out,
        camPivot,
        Vec3(px, rollerCenter.y, rollerCenter.z),
        radius: 0.015,
        segments: 4,
        color: ExerciseRig3D._chromeColor,
        metallic: 0.88,
        roughness: 0.16,
      );
    }
    ExerciseRig3D._addCylinder(
      out,
      rollerCenter - const Vec3(0.20, 0, 0),
      rollerCenter + const Vec3(0.20, 0, 0),
      radius: 0.042,
      segments: 6,
      color: ExerciseRig3D._rubberColor,
      metallic: 0.16,
      roughness: 0.68,
      capEnds: true,
    );
    for (final xSign in const [-1.0, 1.0]) {
      ExerciseRig3D._addCylinder(
        out,
        rollerCenter + Vec3(xSign * 0.195, 0, 0),
        rollerCenter + Vec3(xSign * 0.210, 0, 0),
        radius: 0.044,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// Flagship 3D Pull-Up Power Rig (`barY = 1.04`): culled upright dividers, 45° corner gussets,
  /// dark rubber grips at `x = ±0.35`, and gleaming chrome crossbar!
  static void _addPullUpRig(List<MeshFace3D> out, {required Color accentColor}) {
    const barY = 1.04;
    const halfW = 0.64;
    const totalH = (barY + 0.06) - ExerciseRig3D.floorY;
    const uprightSegs = 4;
    const segHalfH = (totalH / uprightSegs) * 0.5;

    for (final xSign in const [-1.0, 1.0]) {
      final x = xSign * halfW;
      // Vertical upright stanchion (12 hidden internal horizontal divider faces culled!).
      for (var i = 0; i < uprightSegs; i++) {
        final cy = ExerciseRig3D.floorY + (i + 0.5) * (2.0 * segHalfH);
        ExerciseRig3D._addBox(
          out,
          center: Vec3(x, cy, 0.0),
          halfExtents: const Vec3(0.032, segHalfH, 0.032),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
          capTop: i == uprightSegs - 1,
          capBottom: i == 0,
        );
      }
      // Grounded base sled + rubber end bumpers.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(x, ExerciseRig3D.floorY + 0.020, 0.0),
        halfExtents: const Vec3(0.056, 0.020, 0.36),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.70,
        roughness: 0.24,
        capBottom: false,
      );
      // 45° corner steel gusset bracing upright to overhead bar.
      ExerciseRig3D._addCylinder(
        out,
        Vec3(x, barY - 0.18, 0.0),
        Vec3(x - xSign * 0.18, barY, 0.0),
        radius: 0.018,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      // Glowing neon top cap.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(x, barY + 0.075, 0.0),
        halfExtents: const Vec3(0.038, 0.015, 0.038),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.72,
        metallic: 0.62,
        roughness: 0.18,
        capBottom: false,
      );
    }

    // Subdivided overhead chrome pull-up bar.
    const barSegs = 4;
    const barStart = Vec3(-halfW, barY, 0.0);
    const barEnd = Vec3(halfW, barY, 0.0);
    for (var i = 0; i < barSegs; i++) {
      ExerciseRig3D._addCylinder(
        out,
        barStart.lerp(barEnd, i / barSegs),
        barStart.lerp(barEnd, (i + 1) / barSegs),
        radius: 0.022,
        segments: 6,
        color: ExerciseRig3D._chromeColor,
        metallic: 0.92,
        roughness: 0.12,
      );
    }

    // Dark rubber grip sleeves centered right where hands grip at x = ±0.35.
    for (final xSign in const [-1.0, 1.0]) {
      final gx = xSign * 0.35;
      ExerciseRig3D._addCylinder(
        out,
        Vec3(gx - 0.075, barY, 0.0),
        Vec3(gx + 0.075, barY, 0.0),
        radius: 0.026,
        segments: 6,
        color: ExerciseRig3D._rubberColor,
        metallic: 0.14,
        roughness: 0.80,
        capEnds: true,
      );
    }
  }

  /// 6-segment Z-subdivided obsidian exercise mat rendered strictly on `renderLayer: -1`
  /// so floor polygons NEVER occlude the athlete at 3/4, Perfil, or Frente cameras!
  static void _addExerciseMat(List<MeshFace3D> out, {required Color accentColor}) {
    const matSegs = 6;
    const zStart = -0.86;
    const zEnd = 0.82;
    const segLen = (zEnd - zStart) / matSegs;

    // 6-segment Z-subdivided mat body (internal Z divider walls & bottom culled; renderLayer = -1).
    for (var i = 0; i < matSegs; i++) {
      final cz = zStart + (i + 0.5) * segLen;
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.006, cz),
        halfExtents: Vec3(0.42, 0.006, segLen * 0.5),
        color: const Color(0xFF171A2B),
        metallic: 0.14,
        roughness: 0.68,
        capFront: i == matSegs - 1,
        capBack: i == 0,
        capBottom: false,
        renderLayer: -1,
      );
    }
    // Twin subtle neon end-trim bars on renderLayer: -1.
    for (final zTrim in const [-0.85, 0.81]) {
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.007, zTrim),
        halfExtents: const Vec3(0.42, 0.006, 0.014),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.44,
        metallic: 0.50,
        roughness: 0.24,
        capBottom: false,
        capLeft: false,
        capRight: false,
        renderLayer: -1,
      );
    }
  }

  /// 35° Incline Gym Bench: 4-seg subdivided backrest pad (internal dividers culled),
  /// angled seat pan (`topY = -0.49`), neon trim, and steel uprights/stabilizers.
  static void _addInclineBench(List<MeshFace3D> out, {required Color accentColor}) {
    const rad = 35.0 * math.pi / 180.0;
    final spineUp = Vec3(0, math.sin(rad), -math.cos(rad)).normalized();
    const backStart = Vec3(0, -0.482, 0.042);
    final backEnd = backStart + spineUp * 0.82;

    // 4-seg Z-subdivided 35° angled backrest pad (internal divider walls culled!).
    const backSegs = 4;
    for (var i = 0; i < backSegs; i++) {
      final segA = backStart.lerp(backEnd, i / backSegs);
      final segB = backStart.lerp(backEnd, (i + 1) / backSegs);
      ExerciseRig3D._addOrientedPad(
        out,
        a: segA,
        b: segB,
        halfWidth: 0.165,
        halfThick: 0.032,
        color: ExerciseRig3D._benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capA: i == 0,
        capB: i == backSegs - 1,
      );
    }

    // Seat pan (`topY ≈ -0.49`) + neon accent sub-rail.
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, -0.520, 0.18),
      halfExtents: const Vec3(0.168, 0.030, 0.145),
      color: ExerciseRig3D._benchPadColor,
      metallic: 0.18,
      roughness: 0.44,
    );
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, -0.556, 0.18),
      halfExtents: const Vec3(0.150, 0.007, 0.135),
      color: accentColor,
      emissiveColor: accentColor,
      emissiveIntensity: 0.44,
      metallic: 0.55,
      roughness: 0.22,
      capTop: false,
    );

    // Steel support uprights, angled backrest ladder strut, spine rail & floor stabilizers.
    const frontLegH = (-0.56 - ExerciseRig3D.floorY) * 0.5;
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, ExerciseRig3D.floorY + frontLegH, 0.24),
      halfExtents: const Vec3(0.032, frontLegH, 0.032),
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.68,
      roughness: 0.24,
      capTop: false,
      capBottom: false,
    );
    ExerciseRig3D._addCylinder(
      out,
      const Vec3(0, ExerciseRig3D.floorY + 0.04, -0.44),
      backStart.lerp(backEnd, 0.62) - const Vec3(0, 0.04, 0.02),
      radius: 0.024,
      segments: 4,
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.70,
      roughness: 0.24,
    );
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, ExerciseRig3D.floorY + 0.14, -0.10),
      halfExtents: const Vec3(0.024, 0.024, 0.34),
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.68,
      roughness: 0.26,
    );
    for (final zPos in const [-0.44, 0.24]) {
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.020, zPos),
        halfExtents: const Vec3(0.22, 0.020, 0.036),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
  }

  /// Compact Rear Elevation Bench (`z ∈ [-0.74, -0.38], topY = -0.48`) for Bulgarian Split Squat.
  static void _addCompactElevationBench(List<MeshFace3D> out, {required Color accentColor}) {
    const topY = ExerciseRig3D.benchTopY;
    const zStart = -0.74;
    const zEnd = -0.38;
    const segs = 2;
    const segLen = (zEnd - zStart) / segs;

    for (var i = 0; i < segs; i++) {
      final cz = zStart + (i + 0.5) * segLen;
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, topY - 0.034, cz),
        halfExtents: Vec3(0.185, 0.034, segLen * 0.5),
        color: ExerciseRig3D._benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capFront: i == segs - 1,
        capBack: i == 0,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, topY - 0.074, cz),
        halfExtents: Vec3(0.165, 0.007, segLen * 0.48),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.44,
        metallic: 0.55,
        roughness: 0.22,
        capFront: i == segs - 1,
        capBack: i == 0,
        capTop: false,
      );
    }

    const legTop = topY - 0.080;
    const legH = (legTop - ExerciseRig3D.floorY) * 0.5;
    for (final zPos in const [-0.66, -0.46]) {
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + legH, zPos),
        halfExtents: const Vec3(0.032, legH, 0.032),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(0, ExerciseRig3D.floorY + 0.020, zPos),
        halfExtents: const Vec3(0.20, 0.020, 0.032),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
  }

  /// Transverse 4-seg X-subdivided Bench (`x ∈ [-0.52, 0.52], z ∈ [-0.50, -0.20], topY = -0.48`,
  /// NO rack stanchions) dedicated to Barbell Hip Thrust.
  static void _addTransverseHipThrustBench(List<MeshFace3D> out, {required Color accentColor}) {
    const topY = ExerciseRig3D.benchTopY;
    const padSegs = 4;
    const xStart = -0.52;
    const xEnd = 0.52;
    const segW = (xEnd - xStart) / padSegs;

    for (var i = 0; i < padSegs; i++) {
      final cx = xStart + (i + 0.5) * segW;
      ExerciseRig3D._addBox(
        out,
        center: Vec3(cx, topY - 0.036, -0.35),
        halfExtents: Vec3(segW * 0.5, 0.036, 0.15),
        color: ExerciseRig3D._benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capLeft: i == 0,
        capRight: i == padSegs - 1,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(cx, topY - 0.078, -0.35),
        halfExtents: Vec3(segW * 0.48, 0.007, 0.135),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.44,
        metallic: 0.55,
        roughness: 0.22,
        capLeft: i == 0,
        capRight: i == padSegs - 1,
        capTop: false,
      );
    }

    const legTop = topY - 0.084;
    const legH = (legTop - ExerciseRig3D.floorY) * 0.5;
    for (final xPos in const [-0.36, 0.36]) {
      ExerciseRig3D._addBox(
        out,
        center: Vec3(xPos, ExerciseRig3D.floorY + legH, -0.35),
        halfExtents: const Vec3(0.034, legH, 0.034),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(xPos, ExerciseRig3D.floorY + 0.020, -0.35),
        halfExtents: const Vec3(0.036, 0.020, 0.22),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, ExerciseRig3D.floorY + 0.14, -0.35),
      halfExtents: const Vec3(0.36, 0.024, 0.024),
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.68,
      roughness: 0.24,
    );
  }

  /// Modular 3D Cable Machine System: steel stanchion(s), live rising weight stack (`+0.34 * rep`),
  /// pulley wheel disc(s), and dynamic taut 4-segment steel cable (`r = 0.008`) to live handles.
  static void _addCableMachine(
    List<MeshFace3D> out, {
    required ExerciseAnimationType type,
    required SkeletonPose3D pose,
    required double rep,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    void addTower({
      required double tx,
      required double tz,
      required double topY,
      required double stackZDir,
    }) {
      // 4-segment subdivided rear steel stanchion column (culled internal horizontal dividers
      // prevent Painter's Z-overlap with the rising weight stack!).
      const colSegs = 4;
      final totalColH = topY - ExerciseRig3D.floorY;
      final segHalfH = (totalColH / colSegs) * 0.5;
      for (var i = 0; i < colSegs; i++) {
        final cy = ExerciseRig3D.floorY + (i + 0.5) * (2.0 * segHalfH);
        ExerciseRig3D._addBox(
          out,
          center: Vec3(tx, cy, tz + stackZDir * 0.08),
          halfExtents: Vec3(0.038, segHalfH, 0.038),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
          capTop: i == colSegs - 1,
          capBottom: false,
        );
      }
      // Grounded base sled + top beam header cap.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(tx, ExerciseRig3D.floorY + 0.020, tz),
        halfExtents: const Vec3(0.18, 0.020, 0.18),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
        capBottom: false,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(tx, topY + 0.015, tz),
        halfExtents: const Vec3(0.15, 0.015, 0.12),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.52,
        metallic: 0.60,
        roughness: 0.20,
      );
      // Twin slender chrome weight-stack guide rods.
      for (final xOff in const [-0.085, 0.085]) {
        ExerciseRig3D._addCylinder(
          out,
          Vec3(tx + xOff, ExerciseRig3D.floorY + 0.04, tz),
          Vec3(tx + xOff, topY, tz),
          radius: 0.010,
          segments: 4,
          color: ExerciseRig3D._chromeColor,
          metallic: 0.90,
          roughness: 0.14,
        );
      }
      // Stationary lower weight stack base block.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(tx, ExerciseRig3D.floorY + 0.12, tz),
        halfExtents: const Vec3(0.115, 0.08, 0.068),
        color: ExerciseRig3D._bumperColor,
        metallic: 0.34,
        roughness: 0.38,
        capBottom: false,
      );
      // Live rising selected weight stack (+0.34 * rep!) with glowing selector plate stripe.
      final stackCenterY = ExerciseRig3D.floorY + 0.32 + 0.34 * rep;
      ExerciseRig3D._addBox(
        out,
        center: Vec3(tx, stackCenterY, tz),
        halfExtents: const Vec3(0.118, 0.105, 0.072),
        color: const Color(0xFF23283F),
        metallic: 0.42,
        roughness: 0.32,
      );
      ExerciseRig3D._addBox(
        out,
        center: Vec3(tx, stackCenterY + 0.095, tz),
        halfExtents: const Vec3(0.122, 0.012, 0.076),
        color: secondaryAccent,
        emissiveColor: secondaryAccent,
        emissiveIntensity: 0.62,
        metallic: 0.55,
        roughness: 0.20,
      );
    }

    void addPulleyBracket(Vec3 pulleyCenter, Vec3 towerAnchor) {
      ExerciseRig3D._addCylinder(
        out,
        towerAnchor,
        pulleyCenter,
        radius: 0.018,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
    }

    void addPulleyWheel(Vec3 center, Vec3 axis) {
      final dir = axis.normalized();
      ExerciseRig3D._addCylinder(
        out,
        center - dir * 0.014,
        center + dir * 0.014,
        radius: 0.048,
        segments: 8,
        color: ExerciseRig3D._bumperColor,
        metallic: 0.52,
        roughness: 0.28,
        capEnds: true,
      );
      ExerciseRig3D._addCylinder(
        out,
        center - dir * 0.019,
        center + dir * 0.019,
        radius: 0.020,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.60,
        capEnds: true,
      );
    }

    void addLiveCable(Vec3 from, Vec3 to) {
      const cableSegs = 4;
      for (var i = 0; i < cableSegs; i++) {
        ExerciseRig3D._addCylinder(
          out,
          from.lerp(to, i / cableSegs),
          from.lerp(to, (i + 1) / cableSegs),
          radius: 0.008,
          segments: 4,
          color: ExerciseRig3D._chromeColor,
          metallic: 0.88,
          roughness: 0.16,
        );
      }
    }

    final midHand = pose.leftHand.lerp(pose.rightHand, 0.5);

    switch (type) {
      case ExerciseAnimationType.latPulldown:
        addTower(tx: 0.0, tz: 0.50, topY: 1.06, stackZDir: 1.0);
        // Overhead boom arm projecting back to pulley over athlete's hands.
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, 1.05, 0.32),
          halfExtents: const Vec3(0.032, 0.028, 0.20),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
        );
        const pulleyPos = Vec3(0, 1.01, 0.14);
        addPulleyWheel(pulleyPos, Vec3.unitX);
        addLiveCable(pulleyPos, midHand);

        // Low seat (`y = -0.58`) + steel pedestal.
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, -0.614, 0.02),
          halfExtents: const Vec3(0.175, 0.034, 0.16),
          color: ExerciseRig3D._benchPadColor,
          metallic: 0.18,
          roughness: 0.44,
        );
        const seatLegH = (-0.648 - ExerciseRig3D.floorY) * 0.5;
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, ExerciseRig3D.floorY + seatLegH, 0.02),
          halfExtents: const Vec3(0.034, seatLegH, 0.034),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capTop: false,
          capBottom: false,
        );
        // Thigh lock-down roller at `y = -0.40, z = 0.36`.
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, -0.70, 0.36),
          halfExtents: const Vec3(0.026, 0.30, 0.026),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capBottom: false,
        );
        ExerciseRig3D._addCylinder(
          out,
          const Vec3(-0.22, -0.40, 0.36),
          const Vec3(0.22, -0.40, 0.36),
          radius: 0.044,
          segments: 6,
          color: ExerciseRig3D._rubberColor,
          metallic: 0.16,
          roughness: 0.72,
          capEnds: true,
        );
        // Wide chrome lat pulldown bar spanning hands + angled wing tips.
        final lTip = pose.leftHand + const Vec3(0.14, -0.05, 0.0);
        final rTip = pose.rightHand + const Vec3(-0.14, -0.05, 0.0);
        ExerciseRig3D._addCylinder(
          out,
          pose.rightHand,
          pose.leftHand,
          radius: 0.017,
          segments: 6,
          color: ExerciseRig3D._chromeColor,
          metallic: 0.90,
          roughness: 0.12,
        );
        ExerciseRig3D._addCylinder(
          out,
          pose.leftHand,
          lTip,
          radius: 0.019,
          segments: 6,
          color: ExerciseRig3D._rubberColor,
          metallic: 0.18,
          roughness: 0.76,
          capEnds: true,
        );
        ExerciseRig3D._addCylinder(
          out,
          pose.rightHand,
          rTip,
          radius: 0.019,
          segments: 6,
          color: ExerciseRig3D._rubberColor,
          metallic: 0.18,
          roughness: 0.76,
          capEnds: true,
        );

      case ExerciseAnimationType.seatedCableRow:
        addTower(tx: 0.0, tz: 0.74, topY: 0.90, stackZDir: 1.0);
        const pulleyPos = Vec3(0, -0.12, 0.64);
        addPulleyBracket(pulleyPos, const Vec3(0, -0.12, 0.80));
        addPulleyWheel(pulleyPos, Vec3.unitX);

        // Long seated cable row bench pad (`topY = ExerciseRig3D.benchTopY`) + lower rail to tower.
        for (var i = 0; i < 3; i++) {
          final cz = -0.50 + (i + 0.5) * 0.20;
          ExerciseRig3D._addBox(
            out,
            center: Vec3(0, ExerciseRig3D.benchTopY - 0.036, cz),
            halfExtents: const Vec3(0.17, 0.036, 0.10),
            color: ExerciseRig3D._benchPadColor,
            metallic: 0.18,
            roughness: 0.44,
            capFront: i == 2,
            capBack: i == 0,
          );
        }
        const rowLegH = (ExerciseRig3D.benchTopY - 0.072 - ExerciseRig3D.floorY) * 0.5;
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, ExerciseRig3D.floorY + rowLegH, -0.32),
          halfExtents: const Vec3(0.034, rowLegH, 0.034),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capTop: false,
          capBottom: false,
        );
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, ExerciseRig3D.floorY + 0.024, 0.20),
          halfExtents: const Vec3(0.032, 0.024, 0.54),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capBottom: false,
        );
        // Angled steel footplates at `(±0.14, -0.44, 0.56)`.
        for (final xSign in const [-1.0, 1.0]) {
          ExerciseRig3D._addOrientedPad(
            out,
            a: Vec3(xSign * 0.14, -0.54, 0.53),
            b: Vec3(xSign * 0.14, -0.32, 0.62),
            halfWidth: 0.075,
            halfThick: 0.014,
            color: ExerciseRig3D._steelFrameColor,
            metallic: 0.72,
            roughness: 0.26,
          );
        }
        // Chrome V-grip handle + live taut cable to low pulley.
        final vApex = midHand + const Vec3(0, 0, 0.075);
        addLiveCable(pulleyPos, vApex);
        ExerciseRig3D._addCylinder(
          out,
          vApex,
          pose.leftHand,
          radius: 0.016,
          segments: 6,
          color: ExerciseRig3D._chromeColor,
          metallic: 0.90,
          roughness: 0.14,
          capEnds: true,
        );
        ExerciseRig3D._addCylinder(
          out,
          vApex,
          pose.rightHand,
          radius: 0.016,
          segments: 6,
          color: ExerciseRig3D._chromeColor,
          metallic: 0.90,
          roughness: 0.14,
          capEnds: true,
        );
        ExerciseRig3D._addCylinder(
          out,
          pose.leftHand,
          pose.rightHand,
          radius: 0.014,
          segments: 6,
          color: ExerciseRig3D._knurlColor,
          metallic: 0.55,
          roughness: 0.42,
        );

      case ExerciseAnimationType.cableChestFly:
        // Twin cable crossover gantry towers at `x = ±0.88, z = -0.28`, pulleys at `y = 0.48`.
        addTower(tx: -0.88, tz: -0.28, topY: 1.00, stackZDir: -1.0);
        addTower(tx: 0.88, tz: -0.28, topY: 1.00, stackZDir: -1.0);
        // Overhead steel crossbeam bridging the twin towers.
        ExerciseRig3D._addBox(
          out,
          center: const Vec3(0, 1.00, -0.28),
          halfExtents: const Vec3(0.88, 0.028, 0.032),
          color: ExerciseRig3D._steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
        );
        const lPulley = Vec3(0.84, 0.48, -0.24);
        const rPulley = Vec3(-0.84, 0.48, -0.24);
        addPulleyBracket(lPulley, const Vec3(0.88, 0.48, -0.34));
        addPulleyBracket(rPulley, const Vec3(-0.88, 0.48, -0.34));
        addPulleyWheel(lPulley, Vec3.unitZ);
        addPulleyWheel(rPulley, Vec3.unitZ);
        addLiveCable(lPulley, pose.leftHand);
        addLiveCable(rPulley, pose.rightHand);
        // Dual chrome D-handles in athlete's hands.
        for (final h in [pose.leftHand, pose.rightHand]) {
          ExerciseRig3D._addCylinder(
            out,
            h - const Vec3(0, 0.065, 0),
            h + const Vec3(0, 0.065, 0),
            radius: 0.017,
            segments: 6,
            color: ExerciseRig3D._rubberColor,
            metallic: 0.18,
            roughness: 0.78,
            capEnds: true,
          );
        }

      case ExerciseAnimationType.cableTricepPushdown:
        addTower(tx: 0.0, tz: 0.68, topY: 0.98, stackZDir: 1.0);
        const pulleyPos = Vec3(0, 0.92, 0.58);
        addPulleyBracket(pulleyPos, const Vec3(0, 0.92, 0.74));
        addPulleyWheel(pulleyPos, Vec3.unitX);
        // Constant-length braided Y-rope (0% rope stretch!) aligned collinearly along pull vector.
        final pushHalfSpan = (pose.leftHand - pose.rightHand).length * 0.5;
        const pushRopeLen = 0.33;
        final pushToPulley = pulleyPos - midHand;
        final pushPullDir = pushToPulley.length > 1e-4 ? pushToPulley.normalized() : Vec3.unitY;
        final pushRopeStem = math.min(
          math.sqrt(math.max(0.0036, pushRopeLen * pushRopeLen - pushHalfSpan * pushHalfSpan)),
          math.max(0.06, pushToPulley.length - 0.06),
        );
        final knot = midHand + pushPullDir * pushRopeStem;
        addLiveCable(pulleyPos, knot);
        // Braided dark Y-rope arms + neon stopper knobs.
        for (final h in [pose.leftHand, pose.rightHand]) {
          ExerciseRig3D._addCylinder(
            out,
            knot,
            h,
            radius: 0.016,
            segments: 6,
            color: ExerciseRig3D._rubberColor,
            metallic: 0.14,
            roughness: 0.80,
          );
          ExerciseRig3D._addSphereCluster(
            out,
            h + (h - knot).normalized() * 0.025,
            radius: 0.028,
            style: (
              base: accentColor,
              emissive: accentColor,
              intensity: 0.58,
              halo: false,
            ),
          );
        }

      case ExerciseAnimationType.facePull:
        addTower(tx: 0.0, tz: 0.76, topY: 0.98, stackZDir: 1.0);
        const pulleyPos = Vec3(0, 0.74, 0.68);
        addPulleyBracket(pulleyPos, const Vec3(0, 0.74, 0.82));
        addPulleyWheel(pulleyPos, Vec3.unitX);
        // Collinear taut Y-rope knot along eye-level pull vector toward pulley wheel.
        final fpToPulley = pulleyPos - midHand;
        final fpPullDir = fpToPulley.length > 1e-4 ? fpToPulley.normalized() : Vec3.unitZ;
        final fpStem = math.min(0.18, math.max(0.06, fpToPulley.length * 0.52));
        final knot = midHand + fpPullDir * fpStem;
        addLiveCable(pulleyPos, knot);
        for (final h in [pose.leftHand, pose.rightHand]) {
          ExerciseRig3D._addCylinder(
            out,
            knot,
            h,
            radius: 0.016,
            segments: 6,
            color: ExerciseRig3D._rubberColor,
            metallic: 0.14,
            roughness: 0.80,
          );
          ExerciseRig3D._addSphereCluster(
            out,
            h + (h - knot).normalized() * 0.025,
            radius: 0.028,
            style: (
              base: accentColor,
              emissive: accentColor,
              intensity: 0.58,
              halo: false,
            ),
          );
        }

      default:
        break;
    }
  }

  /// Parallel Bar Dip Station: twin bars at `x = ±0.33, y = 0.12`, steel uprights, floor sleds & rubber grips.
  static void _addDipStation(List<MeshFace3D> out, {required Color accentColor}) {
    const barY = 0.12;
    const barHalfX = 0.33;
    const upH = (barY + 0.02 - ExerciseRig3D.floorY) * 0.5;

    for (final xSign in const [-1.0, 1.0]) {
      final bx = xSign * barHalfX;
      // Rear vertical steel upright stanchion.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(bx, ExerciseRig3D.floorY + upH, -0.34),
        halfExtents: const Vec3(0.030, upH, 0.030),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.70,
        roughness: 0.24,
        capBottom: false,
      );
      // Grounded steel floor sled.
      ExerciseRig3D._addBox(
        out,
        center: Vec3(bx, ExerciseRig3D.floorY + 0.020, -0.06),
        halfExtents: const Vec3(0.048, 0.020, 0.38),
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.70,
        roughness: 0.24,
        capBottom: false,
      );
      // Diagonal forward brace strut.
      ExerciseRig3D._addCylinder(
        out,
        Vec3(bx, ExerciseRig3D.floorY + 0.04, 0.16),
        Vec3(bx, barY - 0.02, -0.26),
        radius: 0.018,
        segments: 4,
        color: ExerciseRig3D._steelFrameColor,
        metallic: 0.70,
        roughness: 0.26,
      );
      // Subdivided parallel chrome dip handle bar (`z ∈ [-0.36, 0.32]`).
      const barSegs = 3;
      final bA = Vec3(bx, barY, -0.36);
      final bB = Vec3(bx, barY, 0.32);
      for (var i = 0; i < barSegs; i++) {
        ExerciseRig3D._addCylinder(
          out,
          bA.lerp(bB, i / barSegs),
          bA.lerp(bB, (i + 1) / barSegs),
          radius: 0.021,
          segments: 6,
          color: ExerciseRig3D._chromeColor,
          metallic: 0.90,
          roughness: 0.14,
        );
      }
      // Dark rubber grip sleeve around hand lock position (`z = 0.04`).
      ExerciseRig3D._addCylinder(
        out,
        Vec3(bx, barY, -0.08),
        Vec3(bx, barY, 0.16),
        radius: 0.026,
        segments: 6,
        color: ExerciseRig3D._rubberColor,
        metallic: 0.14,
        roughness: 0.80,
        capEnds: true,
      );
      // Neon accent front end-cap.
      ExerciseRig3D._addCylinder(
        out,
        Vec3(bx, barY, 0.315),
        Vec3(bx, barY, 0.340),
        radius: 0.025,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.64,
        capEnds: true,
      );
    }

    // Rear lower cross-tie stabilizer bar connecting left & right uprights.
    ExerciseRig3D._addBox(
      out,
      center: const Vec3(0, ExerciseRig3D.floorY + 0.28, -0.34),
      halfExtents: const Vec3(barHalfX, 0.024, 0.024),
      color: ExerciseRig3D._steelFrameColor,
      metallic: 0.70,
      roughness: 0.24,
    );
  }
}
