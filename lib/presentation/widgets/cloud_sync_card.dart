import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cloud_sync_provider.dart';
import '../../core/feedback_service.dart';
import '../../core/theme.dart';
import '../../domain/services/sync/sync_selection.dart';
import 'manage_synced_items_sheet.dart';

/// Optional WhatsApp-style Google Drive Backup & Multi-Device Sync card
/// displayed inside Settings -> Data & Backup.
class CloudSyncCard extends ConsumerWidget {
  const CloudSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(cloudSyncProvider);
    final notifier = ref.read(cloudSyncProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark
        ? EpicordiaColors.textPrimaryDark
        : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark
        ? EpicordiaColors.textSecondaryDark
        : EpicordiaColors.textSecondaryLight;
    final borderColor = isDark
        ? EpicordiaColors.borderSubtleDark
        : EpicordiaColors.borderSubtleLight;
    final accentColor = Theme.of(context).colorScheme.primary;
    final errorColor =
        isDark ? EpicordiaColors.errorDark : EpicordiaColors.errorLight;

    final isSyncing = syncState.status == CloudSyncStatus.syncing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header Row
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                syncState.isConnected
                    ? Icons.cloud_done_outlined
                    : Icons.add_to_drive_outlined,
                color: accentColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Google Drive Sync',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (syncState.isConnected
                                  ? Colors.green
                                  : textSecondary)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          syncState.isConnected ? 'Connected' : 'Optional',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: syncState.isConnected
                                ? Colors.green.shade700
                                : textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    syncState.isConnected
                        ? (syncState.account?.email ?? 'Connected Google Account')
                        : 'Saved in your own Google Drive · You control your data',
                    style: TextStyle(fontSize: 12.5, color: textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),

        // Error or Passphrase Required Banner
        if (syncState.status == CloudSyncStatus.passphraseRequired) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline, size: 18, color: Colors.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    syncState.errorMessage ??
                        'Encrypted backup found. Enter your passphrase to unlock.',
                    style: TextStyle(fontSize: 12.5, color: textPrimary),
                  ),
                ),
                TextButton(
                  onPressed: isSyncing
                      ? null
                      : () => _showUnlockPassphraseDialog(context, notifier),
                  child: const Text('Unlock'),
                ),
              ],
            ),
          ),
        ] else if (syncState.errorMessage != null &&
            syncState.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: errorColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: errorColor.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, size: 18, color: errorColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    syncState.errorMessage!,
                    style: TextStyle(fontSize: 12, color: errorColor),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),

        // Not Connected State
        if (!syncState.isConnected) ...[
          Text(
            'Optionally connect your personal Google Drive to back up and sync notes, boards, tasks, timetables, and Epi chats across your devices. Epicordia never stores your data on any external server.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: textSecondary),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: isSyncing
                  ? null
                  : () async {
                      final ok = await notifier.connectGoogleDrive();
                      if (ok) {
                        FeedbackService.showSuccess(
                          'Connected to Google Drive and synced!',
                        );
                      }
                    },
              icon: isSyncing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.cloud_upload_outlined, size: 18),
              label: Text(
                isSyncing ? 'Connecting...' : 'Connect Google Drive',
                style: const TextStyle(fontSize: 13.5),
              ),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
            ),
          ),
        ] else ...[
          // Connected State: Sync Metadata
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.03)
                  : Colors.black.withValues(alpha: 0.025),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                _MetaRow(
                  label: 'This device',
                  value: syncState.deviceName,
                  textSecondary: textSecondary,
                  textPrimary: textPrimary,
                  onEdit: isSyncing
                      ? null
                      : () => _showEditDeviceNameDialog(
                            context,
                            notifier,
                            syncState.deviceName,
                          ),
                ),
                const SizedBox(height: 6),
                _MetaRow(
                  label: 'Last synced',
                  value: isSyncing
                      ? 'Syncing...'
                      : _formatLastSynced(syncState.lastSyncedAt),
                  textSecondary: textSecondary,
                  textPrimary: textPrimary,
                ),
                if (syncState.lastBackupSizeBytes != null) ...[
                  const SizedBox(height: 6),
                  _MetaRow(
                    label: 'Backup size',
                    value: _formatBytes(syncState.lastBackupSizeBytes!),
                    textSecondary: textSecondary,
                    textPrimary: textPrimary,
                  ),
                ],
                const SizedBox(height: 6),
                _MetaRow(
                  label: 'Encryption',
                  value: syncState.e2eeEnabled
                      ? 'End-to-End Encrypted (AES-256)'
                      : 'Standard (Google Drive HTTPS)',
                  textSecondary: textSecondary,
                  textPrimary: syncState.e2eeEnabled
                      ? Colors.green.shade700
                      : textPrimary,
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Sync Scope Selector (Selected Items Only vs All Data)
          Row(
            children: [
              Expanded(
                child: SegmentedButton<SyncScopeMode>(
                  segments: const [
                    ButtonSegment<SyncScopeMode>(
                      value: SyncScopeMode.selectedOnly,
                      label: Text('Selected Only', style: TextStyle(fontSize: 12)),
                      icon: Icon(Icons.checklist_outlined, size: 16),
                    ),
                    ButtonSegment<SyncScopeMode>(
                      value: SyncScopeMode.allData,
                      label: Text('All Data', style: TextStyle(fontSize: 12)),
                      icon: Icon(Icons.cloud_sync_outlined, size: 16),
                    ),
                  ],
                  selected: {syncState.selection.mode},
                  onSelectionChanged: isSyncing
                      ? null
                      : (selected) async {
                          if (selected.isEmpty) return;
                          await notifier.setSyncScopeMode(selected.first);
                        },
                ),
              ),
            ],
          ),

          if (!syncState.selection.isAllData) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: isSyncing
                    ? null
                    : () {
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(18),
                            ),
                          ),
                          builder: (_) => const ManageSyncedItemsSheet(),
                        );
                      },
                icon: const Icon(Icons.tune_outlined, size: 17),
                label: Text(
                  'Choose Items to Sync (${syncState.selection.totalSelectedCount} selected)',
                  style: const TextStyle(fontSize: 13),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: borderColor),
                  foregroundColor: textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 6),

          // Auto-Sync Toggle & End-to-End Encrypted Backup Toggle
          Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    'Auto-Sync Across Devices',
                    style: TextStyle(fontSize: 13.5, color: textPrimary),
                  ),
                  subtitle: Text(
                    'Sync automatically on launch, resume, and after edits',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  value: syncState.autoSyncEnabled,
                  onChanged: isSyncing
                      ? null
                      : (val) => notifier.setAutoSyncEnabled(val),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    'End-to-End Encrypted Backup',
                    style: TextStyle(fontSize: 13.5, color: textPrimary),
                  ),
                  subtitle: Text(
                    'Protect your Drive backup with a private passphrase',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  value: syncState.e2eeEnabled,
                  onChanged: isSyncing
                      ? null
                      : (enable) async {
                          if (enable) {
                            await _showSetPassphraseDialog(context, notifier);
                          } else {
                            final confirmed =
                                await _confirmDisableEncryption(context);
                            if (confirmed) {
                              final ok = await notifier.disableEncryption();
                              if (ok) {
                                FeedbackService.showSuccess(
                                  'End-to-end encryption turned off.',
                                );
                              }
                            }
                          }
                        },
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Sync Now + Disconnect Actions
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: isSyncing
                      ? null
                      : () async {
                          final res = await notifier.syncNow(silent: false);
                          if (res != null) {
                            final msg = res.conflictCopiesCreated > 0
                                ? 'Synced! (${res.conflictCopiesCreated} note conflict copy saved)'
                                : 'Synced to Google Drive!';
                            FeedbackService.showSuccess(msg);
                          }
                        },
                  icon: isSyncing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.sync, size: 17),
                  label: Text(
                    isSyncing ? 'Syncing...' : 'Sync Now',
                    style: const TextStyle(fontSize: 13),
                  ),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: isSyncing
                    ? null
                    : () async {
                        await notifier.disconnectGoogleDrive();
                        FeedbackService.showSuccess(
                          'Disconnected Google Drive. Local data kept safely.',
                        );
                      },
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: isDark
                        ? EpicordiaColors.borderStrongDark
                        : EpicordiaColors.borderStrongLight,
                  ),
                  foregroundColor: textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text('Disconnect', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),

          const SizedBox(height: 6),

          // Delete Cloud Backup Link
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: isSyncing
                  ? null
                  : () async {
                      final confirmed =
                          await _confirmDeleteCloudBackup(context);
                      if (confirmed) {
                        final ok = await notifier.deleteCloudBackup();
                        if (ok) {
                          FeedbackService.showSuccess(
                            'Cloud backup deleted from Google Drive.',
                          );
                        }
                      }
                    },
              icon: Icon(Icons.delete_outline, size: 16, color: errorColor),
              label: Text(
                'Delete Cloud Backup',
                style: TextStyle(fontSize: 12.5, color: errorColor),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _showSetPassphraseDialog(
    BuildContext context,
    CloudSyncNotifier notifier,
  ) async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? localError;

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Set Encryption Passphrase'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your data will be encrypted on this device with AES-256 before uploading to Google Drive. Remember this passphrase — you will need it on your other devices.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Passphrase (min 6 characters)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm Passphrase',
                  border: OutlineInputBorder(),
                ),
              ),
              if (localError != null) ...[
                const SizedBox(height: 8),
                Text(
                  localError!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (passCtrl.text.trim().length < 6) {
                  setState(() => localError = 'Use at least 6 characters.');
                  return;
                }
                if (passCtrl.text != confirmCtrl.text) {
                  setState(() => localError = 'Passphrases do not match.');
                  return;
                }
                Navigator.of(ctx).pop(passCtrl.text.trim());
              },
              child: const Text('Encrypt & Sync'),
            ),
          ],
        ),
      ),
    );

    if (result != null && result.isNotEmpty) {
      final ok = await notifier.enableEncryption(result);
      if (ok) {
        FeedbackService.showSuccess('End-to-end encrypted backup enabled!');
      }
    }
  }

  Future<void> _showUnlockPassphraseDialog(
    BuildContext context,
    CloudSyncNotifier notifier,
  ) async {
    final passCtrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unlock Encrypted Backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the sync passphrase you set on your other device to decrypt and merge your Google Drive backup.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Sync Passphrase',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(passCtrl.text.trim()),
            child: const Text('Unlock & Sync'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      final ok = await notifier.unlockWithPassphrase(result);
      if (ok) {
        FeedbackService.showSuccess('Backup unlocked and synced!');
      }
    }
  }

  Future<void> _showEditDeviceNameDialog(
    BuildContext context,
    CloudSyncNotifier notifier,
    String currentName,
  ) async {
    final ctrl = TextEditingController(text: currentName);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Device Name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Notes synced from this device will appear inside a folder with this name on your other devices.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Device name',
                hintText: 'e.g. Somto\'s Phone or Windows PC',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty) {
      await notifier.setDeviceName(result);
      FeedbackService.showSuccess('Device name updated to "$result"');
    }
  }

  Future<bool> _confirmDisableEncryption(BuildContext context) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disable End-to-End Encryption?'),
        content: const Text(
          'Your Google Drive backup will be re-uploaded without passphrase encryption (still private inside your Google Drive app folder).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Disable'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  Future<bool> _confirmDeleteCloudBackup(BuildContext context) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Google Drive Backup?'),
        content: const Text(
          'This removes Epicordia\'s backup files from your Google Drive. Your local notes, tasks, and boards on this device will NOT be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete Backup'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  String _formatLastSynced(DateTime? dt) {
    if (dt == null) return 'Never';
    final local = dt.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  final Color textSecondary;
  final Color textPrimary;
  final VoidCallback? onEdit;

  const _MetaRow({
    required this.label,
    required this.value,
    required this.textSecondary,
    required this.textPrimary,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12.5, color: textSecondary)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: textPrimary,
              ),
            ),
            if (onEdit != null) ...[
              const SizedBox(width: 4),
              InkWell(
                onTap: onEdit,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.edit_outlined, size: 14, color: textSecondary),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
