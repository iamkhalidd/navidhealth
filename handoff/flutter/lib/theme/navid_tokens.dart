// Navid design tokens. Generated from the Navid design canvas (Foundations,
// S-Components, S-A11y). Change values here, never in widgets.
import 'package:flutter/material.dart';

/// Brand palette. Use the ColorScheme roles in widgets, not these directly.
abstract final class NavidBrand {
  static const forestPine = Color(0xFF16301F);
  static const limeZest = Color(0xFF7DC242);
  static const mintCream = Color(0xFFEAF7E8);
}

/// Light colour tokens. Every text pair passes 4.5:1.
abstract final class NavidLight {
  static const background = Color(0xFFF6FBF4);
  static const surface = Color(0xFFFFFFFF);
  static const tint = Color(0xFFEAF7E8);
  static const indicator = Color(0xFFD9F0CC);
  static const border = Color(0xFFE3EEDF);
  static const borderStrong = Color(0xFFD3E3CC);
  static const fieldOutline = Color(0xFF7F9479); // 3.3:1 on white
  static const text = Color(0xFF17241B);
  static const heading = Color(0xFF16301F);
  static const muted = Color(0xFF5E6B60);
  static const primary = Color(0xFF3F7D24);
  static const primaryPressed = Color(0xFF2F6419);
  static const greenText = Color(0xFF2F6419);
  static const warning = Color(0xFF7A4A00);
  static const warningContainer = Color(0xFFFFF1D6);
  static const danger = Color(0xFF9E1F3D);
  static const dangerContainer = Color(0xFFFCE4EA);
  static const callEnd = Color(0xFFD93A5B);
  static const switchOff = Color(0xFFD3E3CC);
  static const doctorBackground = Color(0xFFF3F6F2);
}

/// Dark colour tokens. Every text pair passes 4.5:1.
abstract final class NavidDark {
  static const background = Color(0xFF0F1A12);
  static const surface = Color(0xFF182A1D);
  static const tint = Color(0xFF20362A);
  static const border = Color(0xFF2C4434);
  static const fieldOutline = Color(0xFF6F8A76); // 4.0:1 on surface
  static const text = Color(0xFFE8F2E4);
  static const heading = Color(0xFFD9F0CC);
  static const muted = Color(0xFFA9BBA9);
  static const primary = Color(0xFF8FD45A);
  static const onPrimary = Color(0xFF0F1A12);
  static const warning = Color(0xFFF2C877);
  static const danger = Color(0xFFFF9DB2);
  static const switchOff = Color(0xFF3A5443);
}

/// 8-pt spacing grid.
abstract final class NavidSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20; // screen side padding
  static const double xxl = 24;
  static const double xxxl = 32;
  static const EdgeInsets screen = EdgeInsets.fromLTRB(20, 16, 20, 24);
  static const EdgeInsets bottomBar = EdgeInsets.fromLTRB(20, 14, 20, 28);
}

/// Corner radii.
abstract final class NavidRadius {
  static const double sm = 12; // chips, small icons
  static const double md = 16; // inputs, list rows, doctor buttons
  static const double lg = 20; // cards
  static const double xl = 24; // sheets
  static const double button = 18; // patient buttons
  static const double back = 14; // 44x44 back button
}

/// Sizes that must not shrink. Use as minimums, never fixed heights.
abstract final class NavidSize {
  static const double touchTarget = 48;
  static const double patientButton = 56;
  static const double doctorButton = 52;
  static const double field = 56;
  static const double backButton = 44;
  static const double maxTextScale = 2.0;
}
