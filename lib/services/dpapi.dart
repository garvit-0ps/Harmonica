import 'dart:ffi';
import 'dart:typed_data';

/// Windows data protection: only this Windows user can decrypt the result.
final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptC = Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<_Blob>, Pointer<Void>,
    Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _Crypt = int Function(Pointer<_Blob>, Pointer<Void>, Pointer<_Blob>, Pointer<Void>,
    Pointer<Void>, int, Pointer<_Blob>);
typedef _AllocC = Pointer<Uint8> Function(Uint32, IntPtr);
typedef _Alloc = Pointer<Uint8> Function(int, int);
typedef _FreeC = Pointer<Void> Function(Pointer<Void>);

Uint8List protect(Uint8List bytes) => _run('CryptProtectData', bytes);
Uint8List unprotect(Uint8List bytes) => _run('CryptUnprotectData', bytes);

Uint8List _run(String name, Uint8List bytes) {
  final kernel = DynamicLibrary.open('kernel32.dll');
  final alloc = kernel.lookupFunction<_AllocC, _Alloc>('LocalAlloc');
  final free = kernel.lookupFunction<_FreeC, _FreeC>('LocalFree');
  final crypt = DynamicLibrary.open('crypt32.dll').lookupFunction<_CryptC, _Crypt>(name);
  // 0x40: zero-filled memory.
  final input = alloc(0x40, sizeOf<_Blob>()).cast<_Blob>();
  final output = alloc(0x40, sizeOf<_Blob>()).cast<_Blob>();
  final data = alloc(0x40, bytes.length + 1);
  try {
    data.asTypedList(bytes.length).setAll(0, bytes);
    input.ref
      ..size = bytes.length
      ..data = data;
    // 1: never show a Windows prompt.
    if (crypt(input, nullptr, nullptr, nullptr, nullptr, 1, output) == 0) {
      throw StateError('Windows could not process the saved sign-in.');
    }
    final result = Uint8List.fromList(output.ref.data.asTypedList(output.ref.size));
    free(output.ref.data.cast());
    return result;
  } finally {
    free(data.cast());
    free(input.cast());
    free(output.cast());
  }
}
