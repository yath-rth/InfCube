using System; using System.Collections; using System.Collections.Generic; using System.Globalization; using System.IO; using System.Reflection; using System.Text; using UnityEngine;
[DefaultExecutionOrder(30000)]
public class RefDriver : MonoBehaviour {
  static RefDriver I; const BindingFlags F=BindingFlags.Instance|BindingFlags.Static|BindingFlags.Public|BindingFlags.NonPublic;
  static string N(float f)=>f.ToString("R",CultureInfo.InvariantCulture);
  static object Get(object o,string f)=>o.GetType().GetField(f,F).GetValue(o);
  static void Set(object o,string f,object v)=>o.GetType().GetField(f,F).SetValue(o,v);
  StringBuilder sb=new StringBuilder(); string mode,file; float dt,speed,dur; bool on; float t0; int lastSide=0; int fixedN; NetworkPlayer np;
  Dictionary<Transform,int> ids=new Dictionary<Transform,int>(); Dictionary<Transform,string> last=new Dictionary<Transform,string>();
  public static void Boot(){ if(I!=null) return; Application.runInBackground=true; var g=new GameObject("RefDriver"); DontDestroyOnLoad(g); I=g.AddComponent<RefDriver>(); }
  void Awake(){ mode=Environment.GetEnvironmentVariable("O_MODE"); file=Environment.GetEnvironmentVariable("O_FILE"); if(mode=="dump"){ Dump(); System.Diagnostics.Process.GetCurrentProcess().Kill(); return; } dt=1f/float.Parse(Environment.GetEnvironmentVariable("O_FPS"),CultureInfo.InvariantCulture); speed=float.Parse(Environment.GetEnvironmentVariable("O_SPEED"),CultureInfo.InvariantCulture); dur=float.Parse(Environment.GetEnvironmentVariable("O_DUR"),CultureInfo.InvariantCulture); Time.captureDeltaTime=dt; StartCoroutine(Run()); }
  IEnumerator Run(){
    yield return new WaitForSeconds(1.5f);
    var im=FindFirstObjectByType<InputManager>(); if(im) im.enabled=false;
    var p=Player.instance; Debug.Log("autoTurn="+Get(p,"autoTurn")+" tileLayer="+((LayerMask)Get(p,"tileLayer")).value+" rot="+Get(p,"rotationSpeed")+" grav="+Get(p,"gravity")+" ahead="+Get(pathSpawner.instance,"tilesAhead")+" autoSync="+Physics.autoSyncTransforms);
    if(mode=="fall") Set(p,"autoTurn",false);
    long s=12345; Func<int> rnd=()=>{ s=(s*1103515245+12345)&0x7fffffff; return (int)(s>>16); };
    var path=new Queue<PathInfo>(); int ps=rnd()%2; for(int i=0;i<1000;i++){ int c=rnd()%3+1; ps^=1; path.Enqueue(new PathInfo{side=ps,count=c}); }
    var w=new WelcomePayload{playerId="player-test",otherId="player-othr",path=path,startSpeed=speed};
    typeof(ConnectionManager).GetMethod("HandleWelcome",F).Invoke(ConnectionManager.instance,new object[]{w});
    np=FindFirstObjectByType<NetworkPlayer>(); sceneManager.instance.Game(); t0=Time.time; fixedN=0; on=true; sb.Append("Z,"+N(Time.time)+","+N(Time.fixedTime)+"\n"); Track();
    while(Time.time-t0<dur) yield return null;
    on=false; File.WriteAllText(file,sb.ToString());
    GameManager.instance.OnPlayerDied(); yield return new WaitForSeconds(0.5f);
    var sv=Application.persistentDataPath+"/savefile.json"; Debug.Log(sv); if(File.Exists(sv)&&mode=="auto") File.Copy(sv,file+".save.json",true);
    yield return new WaitForSeconds(2f); Debug.Log("after reload state="+sceneManager.GameState+" auth="+Auth.instance.isAuthenticated+" lastScore="+PointsManager.instance.lastScore);
    System.Diagnostics.Process.GetCurrentProcess().Kill();
  }
  void FixedUpdate(){ fixedN++; }
  void LateUpdate(){ if(on) Track(); }
  void Track(){
    var p=Player.instance; var a=p.transform.position; var b=np.transform.position; var cube=(GameObject)Get(sceneManager.instance,"cube");
    if(sceneManager.GameState==1){ speed=Mathf.Min(12f,speed+0.01f*dt); p.SetSpeed(speed); np.SetSpeed(speed); }
    if(p.side!=lastSide){ lastSide=p.side; ConnectionManager.instance.pendingTurns.Enqueue(new InputPayload(p.side==-1?0:1,0,a)); }
    sb.Append("P,"+N(Time.time-t0)+","+fixedN+","+sceneManager.GameState+","+N(a.x)+","+N(a.y)+","+N(a.z)+","+N(p.transform.eulerAngles.y)+","+p.side+","+N(b.x)+","+N(b.y)+","+N(b.z)+","+N(np.transform.eulerAngles.y)+","+np.side+","+PointsManager.instance.score+","+N(cube.transform.localScale.x)+"\n");
    var own=(List<Transform>)Get(pathSpawner.instance,"spawnedTiles"); var mir=(List<Transform>)Get(pathSpawner.instance,"spawnedMirrorTiles");
    T(own,0); T(mir,1);
  }
  void T(List<Transform> l,int m){
    for(int i=0;i<l.Count;i++){ var t=l[i]; var o=t.position; var q=t.rotation; var c=t.localScale; var rb=t.GetComponent<Rigidbody>();
      string g=N(o.x)+","+N(o.y)+","+N(o.z)+","+N(q.x)+","+N(q.y)+","+N(q.z)+","+N(q.w)+","+N(c.x)+","+N(c.y)+","+N(c.z)+","+(rb.isKinematic?1:0)+","+(t.gameObject.activeSelf?1:0); string z;
      if(last.TryGetValue(t,out z)&&z==g) continue; last[t]=g; sb.Append("T,"+m+","+i+","+g+"\n"); }
  }
  // golden data for the JSON and random number tests: text as produced by the game's own Newtonsoft.Json on Mono
  void Dump(){
    var o=new StringBuilder(); var st=new Newtonsoft.Json.JsonSerializerSettings{NullValueHandling=Newtonsoft.Json.NullValueHandling.Ignore};
    var fs=new List<float>{0f,-0f,1f,-10.842f,1e-5f,0.0001f,0.1f,1234567f,12345678f,123456789f,-0.004137635f,16777216f,3.4e20f,0.33333334f,97.53097f,1e-7f,-12.07f,0.298f,9999999f,99999.99f,1e16f,1e15f,1e7f,1e-4f};
    var r=new System.Random(7); for(int i=0;i<1500;i++) fs.Add((float)(r.NextDouble()*2000-1000)); for(int i=0;i<300;i++) fs.Add((float)(r.NextDouble()*0.001)); for(int i=0;i<200;i++) fs.Add((float)(r.NextDouble()*1e9));
    foreach(var x in fs) o.Append("F\t"+BitConverter.ToInt32(BitConverter.GetBytes(x),0)+"\t"+Newtonsoft.Json.JsonConvert.SerializeObject(x)+"\n");
    foreach(var m in new[]{ new ClientMessage("join","testing","",null), new ClientMessage("input","testing","player-ab12",new InputPayload(-1,17,new Vector3(-3.5461f,0.2979f,12f))), new ClientMessage("position","testing","player-ab12",new PositionPayload(new Vector3(-0.0041f,-1.0125f,1e-5f))), new ClientMessage("map_over","testing","player-ab12",null)}) o.Append("M\t"+Newtonsoft.Json.JsonConvert.SerializeObject(m,Newtonsoft.Json.Formatting.None,st)+"\n");
    foreach(var seed in new[]{0,1,12345,-7,int.MaxValue,int.MinValue}){ var q=new SeededRandom(seed); o.Append("R\t"+seed); for(int i=0;i<60;i++) o.Append("\t"+q.Next()); o.Append("\t"+q.Next(100)+"\t"+q.Next(-5,1000)+"\t"+N(q.Next(-1f,1f))+"\n"); }
    File.WriteAllText(file,o.ToString());
  }
}
