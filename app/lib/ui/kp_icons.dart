// The 69 standard icons of KeePass, shown as the nearest Material icon, and
// custom icons from the database.
import 'dart:typed_data';

import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const Map<KdbxIcon, IconData> _standard = {
  KdbxIcon.key: Icons.key_outlined,
  KdbxIcon.world: Icons.public,
  KdbxIcon.warning: Icons.warning_amber_outlined,
  KdbxIcon.networkServer: Icons.dns_outlined,
  KdbxIcon.markedDirectory: Icons.folder_special_outlined,
  KdbxIcon.userCommunication: Icons.forum_outlined,
  KdbxIcon.parts: Icons.extension_outlined,
  KdbxIcon.notepad: Icons.sticky_note_2_outlined,
  KdbxIcon.worldSocket: Icons.lan_outlined,
  KdbxIcon.identity: Icons.badge_outlined,
  KdbxIcon.paperReady: Icons.description_outlined,
  KdbxIcon.digicam: Icons.photo_camera_outlined,
  KdbxIcon.irCommunication: Icons.settings_remote_outlined,
  KdbxIcon.multiKeys: Icons.vpn_key_outlined,
  KdbxIcon.energy: Icons.bolt_outlined,
  KdbxIcon.scanner: Icons.scanner_outlined,
  KdbxIcon.worldStar: Icons.travel_explore,
  KdbxIcon.cdRom: Icons.album_outlined,
  KdbxIcon.monitor: Icons.desktop_windows_outlined,
  KdbxIcon.eMail: Icons.email_outlined,
  KdbxIcon.configuration: Icons.tune,
  KdbxIcon.clipboardReady: Icons.assignment_outlined,
  KdbxIcon.paperNew: Icons.note_add_outlined,
  KdbxIcon.screen: Icons.monitor_outlined,
  KdbxIcon.energyCareful: Icons.electric_bolt_outlined,
  KdbxIcon.eMailBox: Icons.inbox_outlined,
  KdbxIcon.disk: Icons.save_outlined,
  KdbxIcon.drive: Icons.storage_outlined,
  KdbxIcon.paperQ: Icons.contact_support_outlined,
  KdbxIcon.terminalEncrypted: Icons.terminal,
  KdbxIcon.console: Icons.terminal,
  KdbxIcon.printer: Icons.print_outlined,
  KdbxIcon.programIcons: Icons.apps,
  KdbxIcon.run: Icons.play_circle_outline,
  KdbxIcon.settings: Icons.settings_outlined,
  KdbxIcon.worldComputer: Icons.computer_outlined,
  KdbxIcon.archive: Icons.archive_outlined,
  KdbxIcon.homebanking: Icons.account_balance_outlined,
  KdbxIcon.driveWindows: Icons.window_outlined,
  KdbxIcon.clock: Icons.schedule,
  KdbxIcon.eMailSearch: Icons.mark_email_unread_outlined,
  KdbxIcon.paperFlag: Icons.flag_outlined,
  KdbxIcon.memory: Icons.memory,
  KdbxIcon.trashBin: Icons.delete_outline,
  KdbxIcon.note: Icons.notes,
  KdbxIcon.expired: Icons.cancel_outlined,
  KdbxIcon.info: Icons.info_outline,
  KdbxIcon.package: Icons.inventory_2_outlined,
  KdbxIcon.folder: Icons.folder_outlined,
  KdbxIcon.folderOpen: Icons.folder_open_outlined,
  KdbxIcon.folderPackage: Icons.folder_zip_outlined,
  KdbxIcon.lockOpen: Icons.lock_open_outlined,
  KdbxIcon.paperLocked: Icons.lock_outline,
  KdbxIcon.checked: Icons.check_circle_outline,
  KdbxIcon.pen: Icons.edit_outlined,
  KdbxIcon.thumbnail: Icons.image_outlined,
  KdbxIcon.book: Icons.menu_book_outlined,
  KdbxIcon.list: Icons.list_alt,
  KdbxIcon.userKey: Icons.manage_accounts_outlined,
  KdbxIcon.tool: Icons.build_outlined,
  KdbxIcon.home: Icons.home_outlined,
  KdbxIcon.star: Icons.star_outline,
  KdbxIcon.tux: Icons.pets_outlined,
  KdbxIcon.feather: Icons.draw_outlined,
  KdbxIcon.apple: Icons.phone_iphone,
  KdbxIcon.wiki: Icons.language,
  KdbxIcon.money: Icons.payments_outlined,
  KdbxIcon.certificate: Icons.workspace_premium_outlined,
  KdbxIcon.blackBerry: Icons.smartphone,
};

IconData standardIcon(KdbxIcon icon) => _standard[icon] ?? Icons.key_outlined;

/// Icon of a group or entry: the custom icon when the database has it,
/// else the standard icon.
class ItemIcon extends StatelessWidget {
  const ItemIcon({super.key, required this.db, required this.item, this.size = 26, this.dim = false});

  final KdbxDatabase db;
  final KdbxItem item;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final custom = item.customIcon;
    if (custom != null) {
      final ci = db.meta.customIcons[custom];
      if (ci != null && ci.data.isNotEmpty) {
        return Opacity(
          opacity: dim ? 0.45 : 1,
          child: Image.memory(Uint8List.fromList(ci.data),
              width: size, height: size, fit: BoxFit.contain, gaplessPlayback: true,
              errorBuilder: (_, _, _) => Icon(standardIcon(item.icon), size: size)),
        );
      }
    }
    final isGroup = item is KdbxGroup;
    return Icon(standardIcon(item.icon),
        size: size, color: dim ? KpColors.grayLine : (isGroup ? KpColors.grayText : KpColors.blue));
  }
}
