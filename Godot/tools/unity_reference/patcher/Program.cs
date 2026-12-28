// Patches Assembly-CSharp.dll of a disposable copy: InputManager.Awake calls RefDriver.Boot(), and every method
// that would reach Unity Gaming Services (the live online leaderboard) becomes a no-op.
using System; using System.IO; using System.Linq; using Mono.Cecil; using Mono.Cecil.Cil;
var managed = args[0];
if (args.Length > 1 && args[1] == "il") { // il <dll> : normalised IL listing, to compare two builds
    foreach (var t in ModuleDefinition.ReadModule(args[2]).GetTypes().OrderBy(t => t.FullName))
        foreach (var m in t.Methods.Where(m => m.HasBody).OrderBy(m => m.FullName))
            Console.WriteLine(m.FullName + " :: " + string.Join(" ; ", m.Body.Instructions.Where(i => i.OpCode != OpCodes.Nop).Select(i => i.OpCode + " " + (i.Operand is Instruction ? "L" : i.Operand is Instruction[] ? "SW" : i.Operand is string s ? '"' + s + '"' : i.Operand?.ToString()))));
    return;
}
var src = Path.Combine(managed, "Assembly-CSharp.dll"); var orig = src + ".orig";
if (!File.Exists(orig)) File.Copy(src, orig);
var res = new DefaultAssemblyResolver(); res.AddSearchDirectory(managed);
var mod = ModuleDefinition.ReadModule(orig, new ReaderParameters { AssemblyResolver = res });
var boot = mod.ImportReference(ModuleDefinition.ReadModule(Path.Combine(managed, "RefDriver.dll"), new ReaderParameters { AssemblyResolver = res }).GetType("RefDriver").Methods.First(m => m.Name == "Boot"));
var awake = mod.GetType("InputManager").Methods.First(m => m.Name == "Awake");
awake.Body.GetILProcessor().InsertBefore(awake.Body.Instructions[0], Instruction.Create(OpCodes.Call, boot));
void Stub(string type, params string[] names) {
    foreach (var m in mod.GetType(type).Methods.Where(m => names.Contains(m.Name))) {
        m.Body = new MethodBody(m); m.CustomAttributes.Clear(); var il = m.Body.GetILProcessor();
        if (m.Name == "Awake" && type == "LeaderboardManager") { il.Emit(OpCodes.Ldarg_0); il.Emit(OpCodes.Stsfld, mod.GetType(type).Fields.First(f => f.Name == "instance")); }
        il.Emit(OpCodes.Ret); Console.WriteLine("stubbed " + m.FullName); } }
Stub("LeaderboardManager", "Awake", "OnEnable", "AddPlayerScore", "LoadPlayers");
if (mod.GetType("AuthManager") != null) Stub("AuthManager", "Start", "SignUp", "SignIn", "SignOut", "UpdatePassword", "UpdatePlayerName");
mod.Write(src);
foreach (var t in mod.GetTypes()) foreach (var m in t.Methods.Where(m => m.HasBody)) foreach (var i in m.Body.Instructions)
    if (i.Operand is MethodReference r && r.DeclaringType.FullName.StartsWith("Unity.Services")) { Console.WriteLine("still references services: " + m.FullName); break; }
