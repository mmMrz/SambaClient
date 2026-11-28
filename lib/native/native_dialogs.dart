// Pure-FFI native folder picker so the app needs no native Flutter plugin
// (and therefore no symlink / Developer Mode to build).
// Uses shell32 SHBrowseForFolderW + SHGetPathFromIDListW; ole32 CoTaskMemFree.
library;

import 'dart:ffi';
import 'dart:io' as io;

import 'package:ffi/ffi.dart';

final _shell32 = DynamicLibrary.open('shell32.dll');
final _ole32 = DynamicLibrary.open('ole32.dll');

// BROWSEINFO (x64). dart:ffi auto-aligns members to native alignment, so no
// explicit padding is required. SizeOf == 56 bytes. Pointer-sized fields are
// declared as plain `int` (an IntPtr in FFI terms).
final class BrowseInfo extends Struct {
  @IntPtr()
  external int hwndOwner;
  @IntPtr()
  external int pidlRoot;
  external Pointer<Utf16> lpszTitle;
  @Int32()
  external int ulFlags;
  @IntPtr()
  external int lpfn;
  @IntPtr()
  external int lParam;
  @Int32()
  external int iImage;
}

const int _bifReturnOnlyFolders = 0x00000002;

typedef _ShBrowseNative = IntPtr Function(
    Pointer<BrowseInfo>, IntPtr, IntPtr);
typedef _ShBrowseDart = int Function(Pointer<BrowseInfo>, int, int);

typedef _ShGetPathNative = IntPtr Function(IntPtr, Pointer<Utf16>, IntPtr);
typedef _ShGetPathDart = int Function(int, Pointer<Utf16>, int);

typedef _CoTaskMemFreeNative = Void Function(IntPtr);
typedef _CoTaskMemFreeDart = void Function(int);

// ShellExecuteW — open a file with its associated Windows default program.
// Returns HINSTANCE (> 32 = success, <= 32 = error code).
typedef _ShellExecuteNative = IntPtr Function(
    IntPtr, Pointer<Utf16>, Pointer<Utf16>,
    Pointer<Utf16>, Pointer<Utf16>, Int32);
typedef _ShellExecuteDart = int Function(
    int, Pointer<Utf16>, Pointer<Utf16>,
    Pointer<Utf16>, Pointer<Utf16>, int);

/// Open a native folder-picker dialog. Returns the chosen folder path, or
/// `null` when the user cancels.
String? pickFolder({String? title}) {
  if (!io.Platform.isWindows) return null;
  try {
    final titlePtr = (title != null && title.isNotEmpty)
        ? title.toNativeUtf16()
        : nullptr.cast<Utf16>();

    final bi = calloc<BrowseInfo>();
    bi.ref
      ..hwndOwner = 0
      ..pidlRoot = 0
      ..lpszTitle = titlePtr
      ..ulFlags = _bifReturnOnlyFolders
      ..lpfn = 0
      ..lParam = 0
      ..iImage = -1;

    final browse = _shell32.lookupFunction<_ShBrowseNative, _ShBrowseDart>(
      'SHBrowseForFolderW',
    );
    final pidl = browse(bi, 0, 0);

    if (titlePtr != nullptr) malloc.free(titlePtr);
    calloc.free(bi);

    if (pidl == 0) return null; // user cancelled

    final buf16 = calloc<Uint16>(32767);
    final buf = buf16.cast<Utf16>();
    final getPath = _shell32.lookupFunction<_ShGetPathNative, _ShGetPathDart>(
      'SHGetPathFromIDListW',
    );
    final ok = getPath(pidl, buf, 32767);

    final freeFn = _ole32
        .lookupFunction<_CoTaskMemFreeNative, _CoTaskMemFreeDart>(
      'CoTaskMemFree',
    );
    freeFn(pidl);

    if (ok == 0) {
      calloc.free(buf16);
      return null;
    }
    final path = buf.toDartString();
    calloc.free(buf16);
    return path.isEmpty ? null : path;
  } catch (_) {
    return null;
  }
}

/// Open [filePath] using the Windows shell's default associated application
/// (equivalent to double-clicking in Explorer). Returns `true` on success.
bool openWithDefault(String filePath) {
  if (!io.Platform.isWindows) return false;
  try {
    final filePtr = filePath.toNativeUtf16();
  final openVerb = 'open'.toNativeUtf16();
  final result = _shell32
      .lookupFunction<_ShellExecuteNative, _ShellExecuteDart>('ShellExecuteW')(
    0, // hwnd
    openVerb.cast<Utf16>(), // lpVerb = "open"
    filePtr, // lpFile
    nullptr.cast<Utf16>(), // lpParameters
    nullptr.cast<Utf16>(), // lpDirectory
    5, // SW_SHOW
  );
  malloc.free(openVerb);
    malloc.free(filePtr);
    return result > 32;
  } catch (_) {
    return false;
  }
}
