import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from function_board import scan


class TestInventory(unittest.TestCase):
    def test_body_binding_signature_and_globals(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source = root / "src/openlrr/test.cpp"
            source.parent.mkdir(parents=True)
            source.write_text("""// <LegoRR.exe @00401234>
int __cdecl Gods98::Test(int x)
{
    return x;
}
// <LegoRR.exe @00401234>
int __cdecl Test(int x);
// <LegoRR.exe @00401333>
#define Legacy ((void (__cdecl* )(int))0x00401333)
// <LegoRR.exe @00401334>
inline int __cdecl Forward(int x)
{
    return ((int(__cdecl*)(int))0x00401334)(x);
}
// <LegoRR.exe @00401335>
// int __cdecl Commented(int x);
// <LegoRR.exe @00401336>
int __cdecl Gods98::noinline(Wrapped)(int x)
{
    return x;
}
// <LegoRR.exe @00500000>
extern int & globs;
""", encoding="utf-8")
            found, unresolved = scan(root)
            self.assertEqual([x[:2] for x in found["00401234"]],
                             [("Gods98::Test", "recovered_body"), ("Test", "signature_only")])
            self.assertEqual(found["00401333"][0][:2], ("Legacy", "address_binding"))
            self.assertEqual(found["00401334"][0][:2], ("Forward", "address_binding"))
            self.assertEqual(found["00401335"][0][:2], ("Commented", "signature_only"))
            self.assertEqual(found["00401336"][0][:2], ("Gods98::Wrapped", "recovered_body"))
            self.assertEqual([x[0] for x in unresolved], ["00500000"])


if __name__ == "__main__":
    unittest.main()
