using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Newtonsoft.Json.Linq;
using UnityEngine;

namespace Elysia.UnityTrial
{
    public sealed class Trial : MonoBehaviour
    {
        private static readonly Vector2 Foot = new Vector2(0.45f, 0.95f);
        private readonly Dictionary<int, Actor> actors = new Dictionary<int, Actor>();
        private Camera view;
        private TerrainView terrain;
        private RoomClient client;
        private int ownId;
        private Vector2 position;
        private bool connecting;
        private bool sending;
        private bool wasMoving;
        private float nextMove;
        private string address = "https://phainonsmilk.ru";
        private string login = "";
        private string password = "";
        private string status = "Войдите игровым аккаунтом.";
        private string place = "";
        private bool demo;

        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
        private static void Boot()
        {
            new GameObject("Elysia Unity trial").AddComponent<Trial>();
        }

        private void Awake()
        {
            view = Camera.main;
            if (view == null)
                view = new GameObject("Elysia camera", typeof(Camera)).GetComponent<Camera>();
            view.clearFlags = CameraClearFlags.SolidColor;
            view.backgroundColor = new Color(0.12f, 0.19f, 0.22f);
            view.orthographic = true;
            view.orthographicSize = 6;
        }

        private void OnGUI()
        {
            GUILayout.BeginArea(new Rect(16, 16, Mathf.Min(530, Screen.width - 32), 175), GUI.skin.box);
            GUILayout.Label("Элизия · Unity");
            if (terrain == null && !connecting)
            {
                address = GUILayout.TextField(address);
                GUILayout.BeginHorizontal();
                GUILayout.Label("Логин", GUILayout.Width(65));
                login = GUILayout.TextField(login);
                GUILayout.Label("Пароль", GUILayout.Width(65));
                password = GUILayout.PasswordField(password, '•');
                GUILayout.EndHorizontal();
                if (GUILayout.Button("Войти") && login.Length != 0 && password.Length != 0)
                {
                    var entered = password;
                    password = "";
                    _ = Join(entered);
                }
#if UNITY_EDITOR
                if (GUILayout.Button("Открыть архивную Долину"))
                    OpenDemo();
#endif
            }
            else if (terrain != null && GUILayout.Button("В меню"))
                Leave();
            GUILayout.Label(terrain != null ? place + " · WASD / стрелки · колесо мыши" : status);
            GUILayout.EndArea();
        }

        private async Task Join(string entered)
        {
            connecting = true;
            status = "Подключение к Элизии…";
            RoomClient room = null;
            try
            {
                room = new RoomClient(address);
                client = room;
                await room.Connect(login, entered);
                await room.Listen((name, payload) => { if (client == room) Receive(name, payload); });
                if (client == room)
                    status = "Соединение закрыто.";
            }
            catch (Exception error)
            {
                if (room == null || client == room)
                    status = "Вход не удался. " + error.Message;
            }
            finally
            {
                if (room != null && client == room)
                    Leave();
                connecting = false;
            }
        }

        private void Receive(string name, JToken payload)
        {
            switch (name)
            {
                case "you":
                    ownId = payload.Value<int>("id");
                    break;
                case "field" when payload["map"] is JObject map:
                    ClearWorld();
                    terrain = new TerrainView(new WorldMap(map));
                    place = payload["location"]?.Value<string>("name") ?? "Элизия";
                    if (payload["cats"] is JArray cats)
                        foreach (var row in cats)
                            SetActor(row);
                    Follow();
                    foreach (var current in actors.Values)
                        FaceCamera(current);
                    break;
                case "move":
                case "update cat":
                    if (terrain != null && payload["x"] != null && payload["y"] != null)
                        SetActor(payload);
                    break;
                case "freemove":
                    if (actors.TryGetValue(payload.Value<int>("id"), out var actor))
                        Place(actor, new Vector2(payload.Value<float>("x"), payload.Value<float>("y")));
                    break;
                case "noplace":
                    status = "Комната недоступна. " + payload.Value<string>("reason");
                    Leave();
                    break;
            }
        }

        private void SetActor(JToken row)
        {
            var id = row.Value<int>("id");
            var x = row.Value<float>("x");
            var y = row.Value<float>("y");
            if (x == 0 && y == 0)
            {
                if (actors.TryGetValue(id, out var gone))
                {
                    gone.Dispose();
                    actors.Remove(id);
                }
                return;
            }

            if (!actors.TryGetValue(id, out var actor))
            {
                actor = new Actor(row.Value<string>("login"));
                actors.Add(id, actor);
            }
            var spriteId = row.Value<string>("sprite");
            if (actor.SpriteId != spriteId)
            {
                actor.SpriteId = spriteId;
                _ = ApplySprite(actor, spriteId);
            }
            var point = new Vector2(row.Value<float?>("fx") ?? x - 1, row.Value<float?>("fy") ?? y - 1);
            Place(actor, point);
            if (id == ownId)
            {
                position = point;
                Follow();
            }
        }

        private async Task ApplySprite(Actor actor, string id)
        {
            try
            {
                byte[] bytes = null;
#if UNITY_EDITOR
                if (demo)
                {
                    var path = Path.Combine(Application.dataPath, "../../public/sprites/test1.png");
                    bytes = File.ReadAllBytes(path);
                }
#endif
                if (bytes == null && client != null)
                    bytes = await client.LoadSprite(id);
                if (bytes != null && actor.Root != null && actor.SpriteId == id)
                    actor.SetSprite(bytes);
            }
            catch (Exception error)
            {
                Debug.LogWarning("Не удалось загрузить окрас: " + error.GetType().Name);
            }
        }

        private void Place(Actor actor, Vector2 point)
        {
            if (terrain == null)
                return;
            var world = terrain.Ground(point + Foot);
            var shift = world.x - actor.Root.transform.position.x;
            if (Mathf.Abs(shift) > 0.001f)
                actor.SpriteRenderer.flipX = shift < 0;
            actor.Root.transform.position = world;
            FaceCamera(actor);
        }

        private void FaceCamera(Actor actor)
        {
            actor.SpriteRenderer.transform.rotation = view.transform.rotation;
            actor.Label.transform.rotation = view.transform.rotation;
        }

        private void Follow()
        {
            if (terrain == null)
                return;
            var target = terrain.Ground(position + Foot);
            view.transform.position = target + new Vector3(0, 12, -12);
            view.transform.LookAt(target);
        }

        private void Update()
        {
            if (terrain == null || !actors.TryGetValue(ownId, out var self))
                return;
            view.orthographicSize = Mathf.Clamp(view.orthographicSize - Input.mouseScrollDelta.y, 3, 16);
            if (Time.unscaledTime < nextMove)
                return;
            nextMove = Time.unscaledTime + 0.055f;
            var direction = new Vector2(
                Axis(KeyCode.D, KeyCode.RightArrow) - Axis(KeyCode.A, KeyCode.LeftArrow),
                Axis(KeyCode.S, KeyCode.DownArrow) - Axis(KeyCode.W, KeyCode.UpArrow));
            var moving = direction.sqrMagnitude > 0;
            if (moving)
            {
                var destination = position + direction.normalized * 0.11f;
                var foot = destination + Foot;
                var step = Mathf.Abs(terrain.Ground(foot).y - terrain.Ground(position + Foot).y);
                if (terrain.Walkable(foot) && step <= 0.321f)
                {
                    position = destination;
                    Place(self, position);
                    Follow();
                }
            }
            if ((moving || wasMoving) && !sending && client != null)
            {
                wasMoving = moving;
                _ = SendPosition(client, !moving);
            }
        }

        private async Task SendPosition(RoomClient room, bool stop)
        {
            sending = true;
            try
            {
                await room.Send("freemove", new JObject {
                    ["x"] = position.x, ["y"] = position.y, ["stop"] = stop,
                    ["foot"] = new JObject { ["dx"] = Foot.x, ["dy"] = Foot.y }
                });
            }
            catch (Exception)
            {
                if (room == client)
                {
                    status = "Связь с комнатой потеряна.";
                    Leave();
                }
            }
            finally
            {
                sending = false;
            }
        }

#if UNITY_EDITOR
        private void OpenDemo()
        {
            try
            {
                var fixture = Path.Combine(Application.dataPath, "../../backups/prod-elysia-map-textured-2026-11-06.json");
                var map = JObject.Parse(File.ReadAllText(fixture));
                var spawn = map["spawns"][0];
                demo = true;
                ownId = 1;
                Receive("field", new JObject {
                    ["map"] = map, ["location"] = new JObject { ["name"] = "Долина · архивная карта" },
                    ["cats"] = new JArray(new JObject {
                        ["id"] = 1, ["x"] = spawn.Value<int>("c") + 1, ["y"] = spawn.Value<int>("r") + 1,
                        ["login"] = "Элизия", ["sprite"] = "test1"
                    })
                });
            }
            catch (Exception error)
            {
                Leave();
                status = "Не удалось открыть архив. " + error.Message;
            }
        }
#endif

        private static int Axis(KeyCode key, KeyCode arrow) => Input.GetKey(key) || Input.GetKey(arrow) ? 1 : 0;

        private void ClearWorld()
        {
            foreach (var actor in actors.Values)
                actor.Dispose();
            actors.Clear();
            terrain?.Dispose();
            terrain = null;
        }

        private void Leave()
        {
            client?.Dispose();
            client = null;
            demo = false;
            wasMoving = false;
            ClearWorld();
        }

        private void OnDestroy() => Leave();

        private sealed class Actor : IDisposable
        {
            public readonly GameObject Root = new GameObject("Cat");
            public readonly SpriteRenderer SpriteRenderer;
            public readonly TextMesh Label;
            public string SpriteId;
            private readonly GameObject fallback;
            private Texture2D texture;

            public Actor(string name)
            {
                var sprite = new GameObject("Coat", typeof(SpriteRenderer));
                sprite.transform.SetParent(Root.transform, false);
                SpriteRenderer = sprite.GetComponent<SpriteRenderer>();
                var label = new GameObject("Name", typeof(TextMesh));
                label.transform.SetParent(Root.transform, false);
                Label = label.GetComponent<TextMesh>();
                Label.text = name;
                Label.anchor = TextAnchor.MiddleCenter;
                Label.fontSize = 42;
                Label.characterSize = 0.055f;
                label.transform.localPosition = Vector3.up * 1.1f;
                fallback = GameObject.CreatePrimitive(PrimitiveType.Capsule);
                fallback.transform.SetParent(Root.transform, false);
                fallback.transform.localPosition = Vector3.up * 0.38f;
                fallback.transform.localScale = new Vector3(0.3f, 0.38f, 0.3f);
            }

            public void SetSprite(byte[] bytes)
            {
                var loaded = new Texture2D(2, 2, TextureFormat.RGBA32, false);
                if (!loaded.LoadImage(bytes, true))
                {
                    Destroy(loaded);
                    return;
                }
                if (SpriteRenderer.sprite != null)
                    Destroy(SpriteRenderer.sprite);
                if (texture != null)
                    Destroy(texture);
                texture = loaded;
                texture.wrapMode = TextureWrapMode.Clamp;
                SpriteRenderer.sprite = Sprite.Create(texture, new Rect(0, 0, texture.width, texture.height),
                    new Vector2(0.5f, 0), texture.height / 0.95f);
                fallback.SetActive(false);
            }

            public void Dispose()
            {
                if (SpriteRenderer.sprite != null)
                    Destroy(SpriteRenderer.sprite);
                if (texture != null)
                    Destroy(texture);
                Destroy(Root);
            }
        }
    }
}
