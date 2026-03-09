import 'package:flutter/material.dart';

// Core background & surfaces
const kBg = Color(0xFF0D0F14);
const kSurface = Color(0xFF151820);
const kSurface2 = Color(0xFF1C1F2A);
const kSurface3 = Color(0xFF222636);

// Borders & accents
const kBorder = Color(0x12FFFFFF);
const kAccent = Color(0xFF7C6FF7); // purple
const kAccent2 = Color(0xFFE879A0); // pink
const kAccent3 = Color(0xFF38D9B4); // teal
const kAccent4 = Color(0xFFF5A623); // orange

// Text
const kText = Color(0xFFEEF0F8);
const kText2 = Color(0xFF8A8FA8);
const kText3 = Color(0xFF555A75);

// Emotions
const kDanger = Color(0xFFF05C6E);
const kHappy = Color(0xFFF5A623);
const kSad = Color(0xFF7C9BFF);
const kCalm = Color(0xFF38D9B4);
const kAngry = Color(0xFFF05C6E);
const kAnxious = Color(0xFFC07AFF);

// Primary gradient (purple → pink)
const LinearGradient kGradPrimary = LinearGradient(
  colors: [kAccent, kAccent2],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

// Teal → purple
const LinearGradient kGradTeal = LinearGradient(
  colors: [kAccent3, kAccent],
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
);

