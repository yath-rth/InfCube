// Reference-capture driver for a DISPOSABLE COPY of the Unity build (patched in by build.sh, started by run.py).
// Runs a small command script given by REF_SCRIPT and writes captures and measurements to REF_OUT.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using Newtonsoft.Json.Linq;
using TMPro;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;
using UnityEngine.UI;

public class RefDriver : MonoBehaviour
{
    static RefDriver I;
    const BindingFlags F = BindingFlags.Instance | BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic;
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
    string outDir;
    int colorIndex = -1;
    bool autopilot; int stopAfter = int.MaxValue, turns;
    List<float> corners; int nextCorner;
    string seqName; float seqInterval, seqNext; int seqIndex;
    readonly List<KeyValuePair<string, Texture2D>> pending = new List<KeyValuePair<string, Texture2D>>();
    readonly List<string> shotsNow = new List<string>();
    StreamWriter track, tiles, events;
    readonly Dictionary<Transform, Vector3> tileLast = new Dictionary<Transform, Vector3>();
    string lastEvent = ""; int lastSide;

    // Called from InputManager.Awake on every scene load.
    public static void Boot()
    {
        Application.runInBackground = true;
        if (I != null) return;
        var go = new GameObject("RefDriver");
        DontDestroyOnLoad(go);
        I = go.AddComponent<RefDriver>();
    }

    // Own window only: a tool window without activation is left alone by tiling window managers, so the client
    // area really gets the requested size, and it does not take the person's focus.
    [DllImport("user32.dll")] static extern bool EnumThreadWindows(uint t, WndProc p, IntPtr l);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    delegate bool WndProc(IntPtr h, IntPtr l);
    static IntPtr found;
    [AOT.MonoPInvokeCallback(typeof(WndProc))] static bool OnWnd(IntPtr h, IntPtr l) { if (IsWindowVisible(h)) { found = h; return false; } return true; }
    IEnumerator Window()
    {
        var sz = Environment.GetEnvironmentVariable("REF_SIZE").Split('x');
        for (int i = 0; i < 40; i++)
        {
            if (i == 0 || Screen.width != int.Parse(sz[0]) || Screen.height != int.Parse(sz[1]))
            {
                Ev("window " + Screen.width + "x" + Screen.height + " ex=" + GetWindowLong(found, -20).ToString("x") + " style=" + GetWindowLong(found, -16).ToString("x"));
                FixWindow();
            }
            yield return new WaitForSecondsRealtime(.1f);
        }
    }
    static void FixWindow()
    {
        var sz = Environment.GetEnvironmentVariable("REF_SIZE").Split('x');
        EnumThreadWindows(GetCurrentThreadId(), OnWnd, IntPtr.Zero);
        if (found == IntPtr.Zero) return;
        ShowWindow(found, 0);
        SetWindowLong(found, -20, GetWindowLong(found, -20) | 0x80 | 0x08000000); // TOOLWINDOW | NOACTIVATE
        SetWindowLong(found, -16, unchecked((int)0x80000000));                      // borderless popup
        SetWindowPos(found, new IntPtr(1), int.Parse(Environment.GetEnvironmentVariable("REF_X") ?? "0"), 0, int.Parse(sz[0]), int.Parse(sz[1]), 0x30); // bottom, no activate
        ShowWindow(found, 8);
    }

    static string N(float v) { return v.ToString("R", Inv); }
    static object Get(object o, string f) { return o.GetType().GetField(f, F).GetValue(o); }

    void Awake()
    {
        outDir = Environment.GetEnvironmentVariable("REF_OUT");
        Directory.CreateDirectory(outDir);
        events = new StreamWriter(Path.Combine(outDir, "events.csv")) { AutoFlush = true };
        events.WriteLine("realtime,time,frame,event");
        SceneManager.sceneLoaded += (s, m) => { Ev("scene_loaded"); OnScene(); };
        OnScene();
        StartCoroutine(Window());
        StartCoroutine(Run(File.ReadAllLines(Environment.GetEnvironmentVariable("REF_SCRIPT"))));
        StartCoroutine(EndOfFrame());
    }

    void Ev(string e) { events.WriteLine(N(Time.realtimeSinceStartup) + "," + N(Time.time) + "," + Time.frameCount + "," + e); }

    void OnScene()
    {
        Debug.developerConsoleEnabled = false;
        corners = null; nextCorner = 0; turns = 0; lastSide = 0;
        tileLast.Clear();
        StartCoroutine(Quiet());
    }

    // The person's own keyboard and mouse must not influence a capture.
    IEnumerator Quiet()
    {
        ApplyColor();
        yield return null;
        var im = FindFirstObjectByType<InputManager>(); if (im != null) im.enabled = false;
        foreach (var m in FindObjectsByType<UnityEngine.EventSystems.BaseInputModule>(FindObjectsSortMode.None)) m.enabled = false;
        ApplyColor();
    }

    // Same arithmetic as GameColorManager.setColor, with a fixed instead of a random index.
    void ApplyColor()
    {
        if (colorIndex < 0) return;
        var g = FindFirstObjectByType<GameColorManager>(FindObjectsInactive.Include); if (g == null) return;
        var c = g.colors[colorIndex];
        g.skybox.SetColor("_SkyColor", c.color1); g.skybox.SetColor("_HorizonColor", c.color2);
        if (g.player != null)
        {
            var p = Color.Lerp(c.color1, c.color2, .5f);
            g.player.SetColor("_BaseColor", new Color(p.r - g.playerTint, p.g - g.playerTint, p.b - g.playerTint, p.a));
        }
    }

    IEnumerator Run(string[] lines)
    {
        foreach (var raw in lines)
        {
            var line = raw.Trim(); if (line == "" || line[0] == '#') continue;
            var a = line.Split(' ');
            Ev("cmd " + (a[0] == "auth" ? "auth" : line));
            IEnumerator w = null;
            try { w = Exec(a); } catch (Exception e) { Ev("EXCEPTION " + e.ToString().Replace("\n", " | ").Replace("\r", "")); }
            if (w != null) yield return StartCoroutine(w);
        }
    }

    static float P(string s) { return float.Parse(s, Inv); }

    IEnumerator Exec(string[] a)
    {
        switch (a[0])
        {
            case "color": colorIndex = int.Parse(a[1]); ApplyColor(); return null;
            case "wait": return Wait(P(a[1]));
            case "auth": return Auth.instance.Register(a[1], a[2]);
            case "search": MatchMaking.instance.StartSearch(); return null;
            case "waitstate": return Until(() => sceneManager.GameState == int.Parse(a[1]), P(a[2]));
            case "waitturns": return Until(() => turns >= int.Parse(a[1]), P(a[2]));
            case "waitz": return Until(() => Player.instance.transform.position.z >= P(a[1]), P(a[2]));
            case "waity": return Until(() => Player.instance.transform.position.y <= P(a[1]), P(a[2]));
            case "waitfound": return Until(() => (bool)Get(MatchMaking.instance, "_opponentFound"), P(a[1]));
            case "waitover": return Until(() => GameManager.instance.isGameOver, P(a[1]));
            case "waitmenu": return Until(() => sceneManager.GameState == 0 && !GameManager.instance.isGameOver, P(a[1]));
            case "autoturn": typeof(Player).GetField("autoTurn", F).SetValue(Player.instance, a[1] == "on"); return null;
            case "auto": autopilot = a[1] == "on"; stopAfter = a.Length > 2 ? int.Parse(a[2]) : int.MaxValue; return null;
            case "shop": GameManager.instance.shop(); return null;
            case "leaderboard": GameManager.instance.showLeaderboard(); return null;
            case "close": GameManager.instance.close(); return null;
            case "reload": SceneManager.LoadScene(0); return null;
            case "shot": shotsNow.Add(a[1]); return null;
            case "seq": seqName = a[1]; seqInterval = P(a[2]); seqNext = 0; seqIndex = 0; return null;
            case "seqstop": seqName = null; return null;
            case "track":
                track = new StreamWriter(Path.Combine(outDir, a[1] + "_frames.csv"));
                track.WriteLine("realtime,time,dt,frame,state,gameover,px,py,pz,prot_y,side,speed,camx,camy,camz,cam_ortho,rx,ry,rz,rrot_y,rside,transMinY,transMaxY,score,cube_scale");
                tiles = new StreamWriter(Path.Combine(outDir, a[1] + "_tiles.csv"));
                tiles.WriteLine("time,id,x,y,z,scale_x,scale_y,scale_z,kinematic,active");
                return null;
            case "trackstop": track.Close(); tiles.Close(); track = tiles = null; return null;
            case "dump": Dump(a[1]); return null;
            case "particles": Particles(a[1]); return null;
            case "skyonly": SkyOnly(); return null;
            case "worldonly": foreach (var c in FindObjectsByType<Canvas>(FindObjectsSortMode.None)) c.enabled = false; return null;
            case "noparticles": foreach (var p in FindObjectsByType<ParticleSystemRenderer>(FindObjectsSortMode.None)) p.enabled = false; return null;
            case "canvas": foreach (var c in FindObjectsByType<Canvas>(FindObjectsSortMode.None)) c.enabled = true; return null;
            case "post": Camera.main.GetComponent<UnityEngine.Rendering.Universal.UniversalAdditionalCameraData>().renderPostProcessing = a[1] == "on"; return null;
            case "timescale": Time.timeScale = P(a[1]); return null;
            case "fakeboard": FakeBoard(int.Parse(a[1])); return null;
            case "flush": return Flush();
            case "quit": return Quit();
        }
        throw new Exception("unknown command " + a[0]);
    }

    IEnumerator Wait(float s) { yield return new WaitForSecondsRealtime(s); }
    IEnumerator Until(Func<bool> f, float timeout)
    {
        float t = Time.realtimeSinceStartup + timeout;
        while (!f()) { if (Time.realtimeSinceStartup > t) { Ev("TIMEOUT"); yield break; } yield return null; }
    }
    IEnumerator Flush()
    {
        foreach (var p in pending)
        {
            File.WriteAllBytes(Path.Combine(outDir, p.Key + ".png"), p.Value.EncodeToPNG());
            Destroy(p.Value);
            yield return null;
        }
        pending.Clear();
    }
    IEnumerator Quit()
    {
        yield return new WaitForEndOfFrame(); yield return null;
        yield return StartCoroutine(Flush());
        if (track != null) { track.Close(); tiles.Close(); track = tiles = null; }
        Ev("quit");
        // Environment.Exit avoids ConnectionManager.OnApplicationQuit touching a null socket.
        System.Diagnostics.Process.GetCurrentProcess().Kill();
    }

    void SkyOnly()
    {
        foreach (var c in FindObjectsByType<Canvas>(FindObjectsSortMode.None)) c.enabled = false;
        foreach (var r in FindObjectsByType<Renderer>(FindObjectsInactive.Include, FindObjectsSortMode.None)) r.enabled = false;
    }

    // Local rows only: the copy never contacts the online leaderboard.
    void FakeBoard(int n)
    {
        var lm = FindFirstObjectByType<LeaderboardManager>(FindObjectsInactive.Include);
        var prefab = (LeaderboardItem)Get(lm, "leaderboardItemPrefab");
        var parent = (RectTransform)Get(lm, "leaderboardItemContainer");
        for (int i = 0; i < n; i++)
        {
            var it = Instantiate(prefab, parent);
            ((TMP_Text)Get(it, "nameTxt")).text = "SampleName#" + (1000 + i);
            ((TMP_Text)Get(it, "rankTxt")).text = i.ToString();
            ((TMP_Text)Get(it, "scoreTxt")).text = (250 - i * 10).ToString();
        }
        lm.pageText.text = "1/1";
    }

    void Update()
    {
        if (Player.instance == null || pathSpawner.instance == null) return;
        if (corners == null)
        {
            var ps = pathSpawner.instance;
            var q = Get(ps, "path") as Queue<PathInfo>;
            if (q != null)
            {
                float z = ((Transform)Get(ps, "startTile")).position.z + 10 * ps.tileSize, d = ps.tileSize / 1.41f;
                corners = new List<float> { z };
                z += (int)Get(ps, "count") * d; corners.Add(z);
                foreach (var pi in q) { z += pi.count * d; corners.Add(z); }
                Ev("welcome playerId=" + ConnectionManager.instance.playerId + " firstSide=" + Get(ps, "side") + " firstCount=" + Get(ps, "count")
                    + " next=" + string.Join(" ", q.Take(12).Select(x => x.side + ":" + x.count).ToArray()));
            }
        }
        if (autopilot && corners != null && sceneManager.GameState == 1 && !GameManager.instance.isGameOver && nextCorner < stopAfter
            && Player.instance.transform.position.z >= corners[nextCorner])
        {
            nextCorner++;
            Player.instance.turn();
        }
        if (Player.instance.side != lastSide)
        {
            lastSide = Player.instance.side; if (lastSide != 0) turns++;
            var p = Player.instance.transform.position;
            Ev("side_change " + turns + " side=" + lastSide + " x=" + N(p.x) + " z=" + N(p.z));
        }
        string st = "state=" + sceneManager.GameState + " over=" + GameManager.instance.isGameOver;
        if (st != lastEvent) { Ev(st); lastEvent = st; }
    }

    void LateUpdate()
    {
        if (track == null || Player.instance == null) return;
        var p = Player.instance.transform; var cam = Camera.main;
        var np = FindFirstObjectByType<NetworkPlayer>();
        var tr = (RectTransform)Get(GameManager.instance, "transition");
        var cube = (GameObject)Get(sceneManager.instance, "cube");
        // Cinemachine moves the camera in its own LateUpdate; EndOfFrame below reads the final value.
        lateRow = string.Join(",", new[] { N(Time.realtimeSinceStartup), N(Time.time), N(Time.deltaTime), Time.frameCount.ToString(),
            sceneManager.GameState.ToString(), GameManager.instance.isGameOver ? "1" : "0", N(p.position.x), N(p.position.y), N(p.position.z),
            N(p.eulerAngles.y), Player.instance.side.ToString(), N(Player.instance.getSpeed()), "{CAM}",
            np ? N(np.transform.position.x) : "", np ? N(np.transform.position.y) : "", np ? N(np.transform.position.z) : "",
            np ? N(np.transform.eulerAngles.y) : "", np ? np.side.ToString() : "",
            tr ? N(tr.offsetMin.y) : "", tr ? N(tr.offsetMax.y) : "", PointsManager.instance.score.ToString(), cube ? N(cube.transform.localScale.x) : "" });
    }
    string lateRow;

    IEnumerator EndOfFrame()
    {
        var eof = new WaitForEndOfFrame();
        while (true)
        {
            yield return eof;
            if (track != null && lateRow != null && Camera.main != null)
            {
                var c = Camera.main; var q = c.transform.position;
                track.WriteLine(lateRow.Replace("{CAM}", N(q.x) + "," + N(q.y) + "," + N(q.z) + "," + N(c.orthographicSize)));
                lateRow = null;
                foreach (var t in FindObjectsByType<Tile>(FindObjectsSortMode.None))
                {
                    var tf = t.transform; Vector3 last;
                    var sig = tf.position + tf.localScale * 100;
                    if (tileLast.TryGetValue(tf, out last) && last == sig) continue;
                    tileLast[tf] = sig;
                    var rb = t.GetComponent<Rigidbody>(); var s = tf.localScale; var o = tf.position;
                    tiles.WriteLine(string.Join(",", new[] { N(Time.time), t.GetInstanceID().ToString(), N(o.x), N(o.y), N(o.z), N(s.x), N(s.y), N(s.z),
                        rb && rb.isKinematic ? "1" : "0", "1" }));
                }
            }
            foreach (var n in shotsNow) Grab(n);
            shotsNow.Clear();
            if (seqName != null && Time.time >= seqNext)
            {
                seqNext = Mathf.Max(seqNext + seqInterval, Time.time);
                Grab(seqName + "_" + (seqIndex++).ToString("D3"));
            }
        }
    }

    void Grab(string name)
    {
        pending.Add(new KeyValuePair<string, Texture2D>(name, ScreenCapture.CaptureScreenshotAsTexture()));
        var c = Camera.main.transform.position; var p = Player.instance.transform.position;
        Ev("frame " + name + " cam=" + N(c.x) + " " + N(c.y) + " " + N(c.z) + " player=" + N(p.x) + " " + N(p.y) + " " + N(p.z));
    }

    // ── state dumps ──
    static JArray V(params float[] v) { return new JArray(v.Select(x => (object)x).ToArray()); }
    static JArray V(Vector3 v) { return V(v.x, v.y, v.z); }
    static JArray V(Color c) { return V(c.r, c.g, c.b, c.a); }
    static JArray V(Quaternion c) { return V(c.x, c.y, c.z, c.w); }
    static JArray V(Matrix4x4 m) { return new JArray(Enumerable.Range(0, 4).Select(r => (object)V(m[r, 0], m[r, 1], m[r, 2], m[r, 3])).ToArray()); }

    static JObject Mat(Material m)
    {
        var o = new JObject { ["name"] = m.name, ["shader"] = m.shader.name, ["queue"] = m.renderQueue, ["keywords"] = new JArray(m.shaderKeywords) };
        for (int i = 0; i < m.shader.GetPropertyCount(); i++)
        {
            var n = m.shader.GetPropertyName(i);
            switch (m.shader.GetPropertyType(i))
            {
                case ShaderPropertyType.Color: o[n] = V(m.GetColor(n)); break;
                case ShaderPropertyType.Vector: var v = m.GetVector(n); o[n] = V(v.x, v.y, v.z, v.w); break;
                case ShaderPropertyType.Float: case ShaderPropertyType.Range: o[n] = m.GetFloat(n); break;
                case ShaderPropertyType.Texture: var t = m.GetTexture(n); if (t) o[n] = t.name + " " + t.width + "x" + t.height; break;
            }
        }
        return o;
    }

    static string PathOf(Transform t) { return t.parent ? PathOf(t.parent) + "/" + t.name : t.name; }

    void Dump(string name)
    {
        var cam = Camera.main;
        var root = new JObject { ["time"] = Time.time, ["screen"] = V(Screen.width, Screen.height), ["dpi"] = Screen.dpi, ["gameState"] = sceneManager.GameState, ["unity"] = Application.unityVersion,
            ["fixedDeltaTime"] = Time.fixedDeltaTime, ["gravity"] = V(Physics.gravity), ["colorSpace"] = QualitySettings.activeColorSpace.ToString(),
            ["quality"] = QualitySettings.names[QualitySettings.GetQualityLevel()], ["pipeline"] = GraphicsSettings.currentRenderPipeline.name,
            ["pipelineAsset"] = JObject.Parse(JsonUtility.ToJson(GraphicsSettings.currentRenderPipeline)),
            ["vSync"] = QualitySettings.vSyncCount, ["targetFrameRate"] = Application.targetFrameRate, ["hdrDisplay"] = SystemInfo.hdrDisplaySupportFlags.ToString() };
        root["camera"] = new JObject { ["position"] = V(cam.transform.position), ["rotation"] = V(cam.transform.rotation), ["euler"] = V(cam.transform.eulerAngles),
            ["orthographic"] = cam.orthographic, ["orthographicSize"] = cam.orthographicSize, ["fov"] = cam.fieldOfView, ["near"] = cam.nearClipPlane, ["far"] = cam.farClipPlane,
            ["aspect"] = cam.aspect, ["worldToCamera"] = V(cam.worldToCameraMatrix), ["projection"] = V(cam.projectionMatrix), ["hdr"] = cam.allowHDR, ["msaa"] = cam.allowMSAA,
            ["clearFlags"] = cam.clearFlags.ToString(), ["background"] = V(cam.backgroundColor) };
        var sh = RenderSettings.ambientProbe; var coeff = new JArray();
        for (int c = 0; c < 3; c++) { var row = new JArray(); for (int k = 0; k < 9; k++) row.Add(sh[c, k]); coeff.Add(row); }
        var dirs = new[] { Vector3.up, Vector3.down, Vector3.forward, Vector3.back, Vector3.left, Vector3.right }; var cols = new Color[6]; sh.Evaluate(dirs, cols);
        var ev = new JObject(); var dn = new[] { "+y", "-y", "+z", "-z", "-x", "+x" }; for (int i = 0; i < 6; i++) ev[dn[i]] = V(cols[i]);
        root["renderSettings"] = new JObject { ["ambientMode"] = RenderSettings.ambientMode.ToString(), ["ambientIntensity"] = RenderSettings.ambientIntensity, ["ambientLight"] = V(RenderSettings.ambientLight),
            ["ambientProbeSH_rgb_x9"] = coeff, ["ambientProbeEvaluated"] = ev, ["reflectionIntensity"] = RenderSettings.reflectionIntensity, ["fog"] = RenderSettings.fog,
            ["defaultReflection"] = ReflectionProbe.defaultTexture ? ReflectionProbe.defaultTexture.name + " " + ReflectionProbe.defaultTexture.width : null, ["reflectionHDR"] = V(ReflectionProbe.defaultTextureHDRDecodeValues.x, ReflectionProbe.defaultTextureHDRDecodeValues.y, ReflectionProbe.defaultTextureHDRDecodeValues.z, ReflectionProbe.defaultTextureHDRDecodeValues.w),
            ["sun"] = RenderSettings.sun ? RenderSettings.sun.name : null, ["skybox"] = Mat(RenderSettings.skybox) };
        var vols = new JArray();
        foreach (var comp in VolumeManager.instance.stack == null ? new VolumeComponent[0] : VolumeManager.instance.baseComponentTypeArray.Select(t => VolumeManager.instance.stack.GetComponent(t)))
        {
            if (comp == null) continue; var o = new JObject { ["type"] = comp.GetType().Name };
            foreach (var f in comp.GetType().GetFields(F)) { var vp = f.GetValue(comp) as VolumeParameter; if (vp != null) { var pi = vp.GetType().GetProperty("value", BindingFlags.Instance | BindingFlags.Public); o[f.Name] = pi == null ? "?" : Convert.ToString(pi.GetValue(vp, null), Inv); } }
            vols.Add(o);
        }
        root["resolvedVolumeStack"] = vols;
        var lights = new JArray(); root["lights"] = lights;
        foreach (var l in FindObjectsByType<Light>(FindObjectsSortMode.None)) lights.Add(new JObject { ["path"] = PathOf(l.transform), ["type"] = l.type.ToString(), ["color"] = V(l.color), ["finalColor_linear"] = V(l.color.linear * l.intensity), ["intensity"] = l.intensity,
            ["useColorTemperature"] = l.useColorTemperature, ["colorTemperature"] = l.colorTemperature, ["forward"] = V(l.transform.forward), ["euler"] = V(l.transform.eulerAngles), ["shadows"] = l.shadows.ToString(), ["shadowStrength"] = l.shadowStrength, ["shadowBias"] = l.shadowBias, ["shadowNormalBias"] = l.shadowNormalBias, ["bake"] = l.bakingOutput.lightmapBakeType.ToString() });
        var mats = new Dictionary<int, JObject>(); var objs = new JArray(); root["objects"] = objs;
        foreach (var t in FindObjectsByType<Transform>(FindObjectsSortMode.InstanceID).OrderBy(x => PathOf(x), StringComparer.Ordinal))
        {
            if (t.root.name == "RefDriver") continue;
            var o = new JObject { ["path"] = PathOf(t), ["layer"] = t.gameObject.layer, ["position"] = V(t.position), ["euler"] = V(t.eulerAngles), ["localScale"] = V(t.localScale), ["lossyScale"] = V(t.lossyScale) };
            o["components"] = new JArray(t.GetComponents<Component>().Where(c => c && !(c is Transform)).Select(c => c.GetType().Name + ((c is Behaviour && !((Behaviour)c).enabled) ? "(off)" : "")).ToArray());
            var rt = t as RectTransform;
            if (rt != null)
            {
                var k = new Vector3[4]; rt.GetWorldCorners(k);
                o["screenRect_xywh_topleft"] = V(k[0].x, Screen.height - k[2].y, k[2].x - k[0].x, k[2].y - k[0].y);
                o["rect"] = V(rt.rect.width, rt.rect.height); o["anchored"] = V(rt.anchoredPosition.x, rt.anchoredPosition.y);
            }
            var cv = t.GetComponent<Canvas>(); if (cv) o["canvas"] = new JObject { ["scaleFactor"] = cv.scaleFactor, ["mode"] = cv.renderMode.ToString(), ["pixelRect"] = V(cv.pixelRect.width, cv.pixelRect.height) };
            var tx = t.GetComponent<TMP_Text>();
            if (tx) { var b = tx.textBounds; var bl = t.TransformPoint(b.min); var tr2 = t.TransformPoint(b.max);
                o["tmp"] = new JObject { ["text"] = tx.text, ["font"] = tx.font.name, ["material"] = Mat(tx.fontSharedMaterial), ["fontSize"] = tx.fontSize, ["autoSize"] = tx.enableAutoSizing, ["style"] = tx.fontStyle.ToString(), ["align"] = tx.alignment.ToString(), ["color"] = V(tx.color), ["charSpacing"] = tx.characterSpacing, ["glyphBounds_xywh_topleft"] = V(bl.x, Screen.height - tr2.y, tr2.x - bl.x, tr2.y - bl.y) }; }
            var im = t.GetComponent<Image>(); if (im) o["image"] = new JObject { ["sprite"] = im.sprite ? im.sprite.name : null, ["color"] = V(im.color), ["type"] = im.type.ToString(), ["ppuMultiplier"] = im.pixelsPerUnitMultiplier, ["preserveAspect"] = im.preserveAspect, ["renderedColor"] = V(im.canvasRenderer.GetColor()), ["enabled"] = im.enabled };
            var mf = t.GetComponent<MeshFilter>(); if (mf && mf.sharedMesh) o["mesh"] = new JObject { ["name"] = mf.sharedMesh.name, ["bounds"] = V(mf.sharedMesh.bounds.size), ["center"] = V(mf.sharedMesh.bounds.center), ["submeshes"] = mf.sharedMesh.subMeshCount, ["vertices"] = mf.sharedMesh.vertexCount };
            var r = t.GetComponent<Renderer>();
            if (r) { o["rendererEnabled"] = r.enabled; o["shadowCasting"] = r.shadowCastingMode.ToString(); o["receiveShadows"] = r.receiveShadows; o["lightProbe"] = r.lightProbeUsage.ToString(); o["reflectionProbe"] = r.reflectionProbeUsage.ToString(); o["sortingOrder"] = r.sortingOrder;
                o["materials"] = new JArray(r.sharedMaterials.Where(m => m).Select(m => { mats[m.GetInstanceID()] = Mat(m); return (object)(m.name + "#" + m.GetInstanceID()); }).ToArray()); }
            var pt = t.GetComponent<ParticleSystem>(); if (pt) o["particles"] = Psys(pt, false);
            objs.Add(o);
        }
        var mo = new JObject(); foreach (var m in mats) mo[m.Value["name"] + "#" + m.Key] = m.Value; root["materials"] = mo;
        File.WriteAllText(Path.Combine(outDir, name + ".json"), root.ToString());
    }

    static JObject Psys(ParticleSystem ps, bool full)
    {
        var buf = new ParticleSystem.Particle[Math.Max(1, ps.particleCount)]; int n = ps.GetParticles(buf); var a = buf.Take(n).ToArray();
        var o = new JObject { ["count"] = n, ["isPlaying"] = ps.isPlaying, ["time"] = ps.time, ["simSpace"] = ps.main.simulationSpace.ToString(), ["scaling"] = ps.main.scalingMode.ToString() };
        if (n > 0)
        {
            Func<Func<ParticleSystem.Particle, float>, JArray> mm = f => V(a.Min(f), a.Average(f), a.Max(f));
            o["min_mean_max"] = new JObject { ["size"] = mm(p => p.GetCurrentSize(ps)), ["startSize"] = mm(p => p.startSize), ["speed"] = mm(p => p.totalVelocity.magnitude), ["vx"] = mm(p => p.totalVelocity.x), ["vy"] = mm(p => p.totalVelocity.y), ["vz"] = mm(p => p.totalVelocity.z),
                ["life"] = mm(p => p.startLifetime), ["remaining"] = mm(p => p.remainingLifetime), ["x"] = mm(p => p.position.x), ["y"] = mm(p => p.position.y), ["z"] = mm(p => p.position.z), ["rotZ"] = mm(p => p.rotation3D.z), ["angVelZ"] = mm(p => p.angularVelocity3D.z), ["alpha"] = mm(p => p.GetCurrentColor(ps).a) };
        }
        if (full) o["list"] = new JArray(a.Select(p => (object)new JObject { ["pos"] = V(p.position), ["vel"] = V(p.totalVelocity), ["size"] = p.GetCurrentSize(ps), ["rot"] = V(p.rotation3D), ["life"] = p.startLifetime, ["remaining"] = p.remainingLifetime, ["color"] = V(p.GetCurrentColor(ps)) }).ToArray());
        return o;
    }

    void Particles(string name)
    {
        var o = new JObject { ["time"] = Time.time };
        foreach (var ps in FindObjectsByType<ParticleSystem>(FindObjectsSortMode.InstanceID)) o[PathOf(ps.transform)] = Psys(ps, true);
        File.WriteAllText(Path.Combine(outDir, name + ".json"), o.ToString());
    }
}
