import 'package:flutter/material.dart';

/// Shared avatar data — mirrors the starter/earnable lists baked into
/// AvatarPickerScreen (lib/widgets/avatar_picker_screen.dart), duplicated
/// here so the Wardrobe screens can render the same catalog without
/// depending on that file. The picker's layout, selection logic, borders and
/// copy stay as they are; only avatar rendering may change, via `avatarArt`
/// (lib/widgets/avatars/avatar_art.dart).
class AvatarCatalogEntry {
  final String id;
  final String emoji;
  final String name;
  final Color color;
  final Color borderColor;
  final bool isStarter;
  final String? unlockReq;

  const AvatarCatalogEntry({
    required this.id,
    required this.emoji,
    required this.name,
    required this.color,
    required this.borderColor,
    required this.isStarter,
    this.unlockReq,
  });
}

const List<AvatarCatalogEntry> avatarCatalog = [
  AvatarCatalogEntry(
    id: 'lion', emoji: '🦁', name: 'Lion',
    color: Color(0xFFD85A30), borderColor: Color(0xFFC07010), isStarter: true,
  ),
  AvatarCatalogEntry(
    id: 'wolf', emoji: '🐺', name: 'Wolf',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: true,
  ),
  AvatarCatalogEntry(
    id: 'bear', emoji: '🐻', name: 'Bear',
    color: Color(0xFF0F6E56), borderColor: Color(0xFF108B6C), isStarter: true,
  ),
  AvatarCatalogEntry(
    id: 'eagle', emoji: '🦅', name: 'Eagle',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: false,
    unlockReq: '30-day streak',
  ),
  AvatarCatalogEntry(
    id: 'shark', emoji: '🦈', name: 'Shark',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: false,
    unlockReq: '60-day streak',
  ),
  AvatarCatalogEntry(
    id: 'gorilla', emoji: '🦍', name: 'Gorilla',
    color: Color(0xFF0F6E56), borderColor: Color(0xFF108B6C), isStarter: false,
    unlockReq: '100-day streak',
  ),
  AvatarCatalogEntry(
    id: 'tiger', emoji: '🐯', name: 'Tiger',
    color: Color(0xFFD85A30), borderColor: Color(0xFFC07010), isStarter: false,
    unlockReq: '50 co-ops',
  ),
  AvatarCatalogEntry(
    id: 'buffalo', emoji: '🦬', name: 'Buffalo',
    color: Color(0xFF0F6E56), borderColor: Color(0xFF108B6C), isStarter: false,
    unlockReq: 'Level 5',
  ),
  AvatarCatalogEntry(
    id: 'robot', emoji: '🤖', name: 'Robot',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: false,
    unlockReq: 'Level 10',
  ),
  AvatarCatalogEntry(
    id: 'flexed', emoji: '💪', name: 'Flex',
    color: Color(0xFFD85A30), borderColor: Color(0xFFC07010), isStarter: false,
    unlockReq: '90-day streak',
  ),
  AvatarCatalogEntry(
    id: 'weightlifter', emoji: '🏋️', name: 'Lifter',
    color: Color(0xFF0F6E56), borderColor: Color(0xFF108B6C), isStarter: false,
    unlockReq: '100 co-ops',
  ),
  AvatarCatalogEntry(
    id: 'runner', emoji: '🏃', name: 'Runner',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: false,
    unlockReq: '150 co-ops',
  ),
  // Bought in the Shop: drawn wherever they are worn, listed only for owners
  // (the wardrobe's Bought row). The starter and earnable lists leave them out.
  AvatarCatalogEntry(
    id: 'alien', emoji: '👽', name: 'Alien',
    color: Color(0xFF0F6E56), borderColor: Color(0xFF108B6C), isStarter: false,
    unlockReq: 'From the Shop',
  ),
  AvatarCatalogEntry(
    id: 'ninja', emoji: '🥷', name: 'Ninja',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: false,
    unlockReq: 'From the Shop',
  ),
  AvatarCatalogEntry(
    id: 'phoenix', emoji: '🦅', name: 'Phoenix',
    color: Color(0xFFD85A30), borderColor: Color(0xFFC07010), isStarter: false,
    unlockReq: 'From the Shop',
  ),
  AvatarCatalogEntry(
    id: 'unicorn', emoji: '🦄', name: 'Unicorn',
    color: Color(0xFF185FA5), borderColor: Color(0xFF5889B7), isStarter: false,
    unlockReq: 'From the Shop',
  ),
  AvatarCatalogEntry(
    id: 'dragon', emoji: '🐉', name: 'Dragon',
    color: Color(0xFF0F6E56), borderColor: Color(0xFF108B6C), isStarter: false,
    unlockReq: 'From the Shop',
  ),
];

/// The avatar id for a `shop_items.asset_id`: the bought ones carry an
/// `avatar_` prefix there ('avatar_alien' is 'alien'), the earned ones none.
String avatarIdForAsset(String assetId) =>
    assetId.startsWith('avatar_') ? assetId.substring('avatar_'.length) : assetId;

AvatarCatalogEntry avatarCatalogById(String id) =>
    avatarCatalog.firstWhere((a) => a.id == id, orElse: () => avatarCatalog.first);

/// The one emoji lookup for an avatar id: UserAvatar, the picker, the unlock
/// tree and the push avatar all read it. An unknown or missing id gets the
/// lion, the first catalogue entry.
String avatarEmoji(String? id) => avatarCatalogById(id ?? 'lion').emoji;
