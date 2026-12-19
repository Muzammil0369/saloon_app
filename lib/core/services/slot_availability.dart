// lib/core/services/slot_availability.dart
// Pure logic for staff-aware booking slots. No Firebase calls here.
// Times are minutes from midnight: 2:30 PM = 870.
import 'dart:math' as math;

const int kSlotStepMinutes = 15;

int hhmmToMinutes(String hhmm) {
  final p = hhmm.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}

/// 870 -> "02:30 PM" (same format the app already stores in timeSlot).
String minutesToLabel(int m) {
  final mm = m % (24 * 60);
  final h24 = mm ~/ 60;
  final min = (mm % 60).toString().padLeft(2, '0');
  final suffix = h24 >= 12 ? 'PM' : 'AM';
  final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
  return '${h12.toString().padLeft(2, '0')}:$min $suffix';
}

/// "02:30 PM" -> 870. Returns null if the text is not in that format.
int? labelToMinutes(String label) {
  final parts = label.trim().split(' ');
  if (parts.length != 2) return null;
  final hm = parts[0].split(':');
  if (hm.length != 2) return null;
  final h = int.tryParse(hm[0]);
  final m = int.tryParse(hm[1]);
  if (h == null || m == null) return null;
  final h24 = (h % 12) + (parts[1].toUpperCase() == 'PM' ? 12 : 0);
  return h24 * 60 + m;
}

class Span {
  final int start;
  final int end;
  const Span(this.start, this.end);
  bool overlaps(int s, int e) => s < end && e > start;
}

/// A booking's occupied time. New bookings store startMin and durationMin.
/// Older bookings only have timeSlot, so they count as 30 minutes.
Span? spanFromBooking(Map<String, dynamic> d) {
  final start = (d['startMin'] as num?)?.toInt() ??
      labelToMinutes(d['timeSlot'] as String? ?? '');
  if (start == null) return null;
  final duration = (d['durationMin'] as num?)?.toInt() ?? 30;
  return Span(start, start + duration);
}

/// Owner-set breaks, stored as [{from: '13:00', to: '13:30', days: [1..7]}].
List<Map<String, dynamic>> breaksFromData(dynamic raw) {
  return (raw as List?)
      ?.map((e) => Map<String, dynamic>.from(e as Map))
      .toList() ??
      <Map<String, dynamic>>[];
}

/// Breaks that apply on [day]. days uses DateTime.weekday (1 = Mon ... 7 = Sun).
List<Span> breaksForDay(List<dynamic> breaks, DateTime day) {
  final spans = <Span>[];
  for (final raw in breaks) {
    final b = Map<String, dynamic>.from(raw as Map);
    final days = (b['days'] as List?)?.map((e) => (e as num).toInt()).toList();
    if (days != null && !days.contains(day.weekday)) continue;
    spans.add(Span(
      hhmmToMinutes(b['from'] as String),
      hhmmToMinutes(b['to'] as String),
    ));
  }
  return spans;
}

enum SlotState { free, past, busy, onBreak }

class SlotInfo {
  final int start;
  final SlotState state;
  final int? until; // busy or onBreak: when this staff member is free again
  const SlotInfo(this.start, this.state, [this.until]);
}

/// Every slot for ONE staff member on ONE day.
List<SlotInfo> slotsForStaff({
  required int openMin,
  required int closeMin,
  required int durationMin,
  required List<Span> busy,
  required List<Span> breaks,
  int? nowMinutes,
}) {
  final out = <SlotInfo>[];
  for (int s = openMin; s + durationMin <= closeMin; s += kSlotStepMinutes) {
    final e = s + durationMin;

    if (nowMinutes != null && s < nowMinutes) {
      out.add(SlotInfo(s, SlotState.past));
      continue;
    }

    final booked = busy.where((b) => b.overlaps(s, e)).toList();
    if (booked.isNotEmpty) {
      out.add(SlotInfo(
          s, SlotState.busy, booked.map((b) => b.end).reduce(math.max)));
      continue;
    }

    final rest = breaks.where((b) => b.overlaps(s, e)).toList();
    if (rest.isNotEmpty) {
      out.add(SlotInfo(
          s, SlotState.onBreak, rest.map((b) => b.end).reduce(math.max)));
      continue;
    }

    out.add(SlotInfo(s, SlotState.free));
  }
  return out;
}