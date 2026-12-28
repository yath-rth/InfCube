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
  void Awake(){ mode=Environment.GetEnvironmentVariable("O_MODE"); file=Environment.GetEnvironmentVariable("O_FILE"); dt=1f/float.Parse(Environment.GetEnvironmentVariable("O_FPS"),CultureInfo.InvariantCulture); speed=float.Parse(Environment.GetEnvironmentVariable("O_SPEED"),CultureInfo.InvariantCulture); dur=float.Parse(Environment.GetEnvironmentVariable("O_DUR"),CultureInfo.InvariantCulture); Time.captureDeltaTime=dt; StartCoroutine(Run()); }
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
}
