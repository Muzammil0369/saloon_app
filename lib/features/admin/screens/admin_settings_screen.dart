import 'package:saloon_app/core/theme/theme_helper.dart';
// lib/features/admin/screens/admin_settings_screen.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';

import '../controllers/admin_controller.dart';

class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  bool _isResetting = false;
  String _statusMessage = '';

  Future<int> _countCollection(String collection) async {
    final snapshot = await FirebaseFirestore.instance.collection(collection).get();
    return snapshot.docs.length;
  }

  Future<Map<String, String>> _getCurrentAdminInfo() async {
    final user = FirebaseAuth.instance.currentUser;
    final userId = user?.uid ?? 'unknown';
    final userEmail = user?.email ?? 'unknown';

    String userName = 'Unknown Admin';
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(userId).get();
      if (doc.exists) {
        userName = doc.data()?['name'] ?? doc.data()?['fullName'] ?? userEmail;
      }
    } catch (_) {}

    return {'id': userId, 'name': userName, 'email': userEmail};
  }

  void _refreshDashboardStats() {
    try {
      final controller = Get.find<AdminController>();
      controller.refreshStats();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Dashboard stats refreshed successfully!'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error refreshing stats: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<Map<String, int>> _getCounts() async {
    return {
      'customers': await _countCollection('users'),
      'owners': await _countCollection('owners'),
      'bookings': await _countCollection('bookings'),
      'transactions': await _countCollection('transactions'),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ThemeHelper(context).backgroundColor,
      appBar: AppBar(
        title: Text('settings'.tr),
        backgroundColor: ThemeHelper(context).cardColor,
        elevation: 0,
        iconTheme: IconThemeData(color: ThemeHelper(context).textColor),
        titleTextStyle: TextStyle(color: ThemeHelper(context).textColor, fontSize: 18, fontWeight: FontWeight.w600),
      ),
      body: _isResetting
          ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const CircularProgressIndicator(), const SizedBox(height: 24), Text(_statusMessage, style: const TextStyle(fontSize: 16))]))
          : SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FutureBuilder<Map<String, int>>(
            future: _getCounts(),
            builder: (context, snapshot) {
              final counts = snapshot.data ?? {};
              return Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: ThemeHelper(context).cardColor, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeHelper(context).borderColor)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Database Overview', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: ThemeHelper(context).cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: ThemeHelper(context).borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Dashboard Management', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _refreshDashboardStats,
                            icon: const Icon(Icons.refresh, color: Colors.white),
                            label: const Text('Refresh Dashboard Stats', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  Row(children: [
                    _countCard('Users', '${counts['customers'] ?? 0}', Colors.blue, Icons.people),
                    const SizedBox(width: 12),
                    _countCard('Owners', '${counts['owners'] ?? 0}', Colors.orange, Icons.store),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    _countCard('Bookings', '${counts['bookings'] ?? 0}', Colors.green, Icons.calendar_today),
                    const SizedBox(width: 12),
                    _countCard('Transactions', '${counts['transactions'] ?? 0}', Colors.purple, Icons.receipt),
                  ]),
                ]),
              );
            },
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: ThemeHelper(context).cardColor, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeHelper(context).borderColor)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Admin Account', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text('Logged in as: ${FirebaseAuth.instance.currentUser?.email ?? "Admin"}', style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 4),
              Text('UID: ${FirebaseAuth.instance.currentUser?.uid ?? "N/A"}', style: TextStyle(fontSize: 12, color: ThemeHelper(context).mutedTextColor)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _countCard(String title, String count, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(count, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
          Text(title, style: TextStyle(fontSize: 12, color: ThemeHelper(context).mutedTextColor)),
        ]),
      ),
    );
  }
}