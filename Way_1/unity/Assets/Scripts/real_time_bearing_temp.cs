using UnityEngine;
using System.Net.Sockets;
using System.IO;
using System.Threading;

public class BearingTemperature : MonoBehaviour
{
    private Renderer rend;
    public string host = "127.0.0.1";
    public int port = 5001;

    TcpClient client;
    StreamReader reader;
    Thread receiveThread;

    private float temperature = 30f;

    void Start()
    {
        rend = GetComponentInChildren<Renderer>();

        client = new TcpClient(host, port);
        reader = new StreamReader(client.GetStream());
        receiveThread = new Thread(ReceiveLoop);
        receiveThread.Start();
    }

    void ReceiveLoop()
    {
        try
        {
            while (true)
            {
                string line = reader.ReadLine();

                if (string.IsNullOrEmpty(line)) continue;

                if (float.TryParse(line, out float temp))
                    temperature = temp;

            }
        }
        catch (System.Exception e)
        {
            Debug.LogError($"TCP error: {e.Message}");
        }
    }

    void Update()
    {
        float t = Mathf.InverseLerp(28f, 38f, temperature);

        // Stage 1: blue → green (28-31°C)
        // Stage 2: green → yellow (31-34°C)  
        // Stage 3: yellow → red (34-38°C)
        Color c;
        if (t < 0.33f)
            c = Color.Lerp(Color.blue, Color.green, t / 0.33f);
        else if (t < 0.66f)
            c = Color.Lerp(Color.green, Color.yellow, (t - 0.33f) / 0.33f);
        else
            c = Color.Lerp(Color.yellow, Color.red, (t - 0.66f) / 0.34f);

        rend.material.color = c;
        Debug.Log($"temp: {temperature}  t: {t:F2}  color: {c}");
    }

    void OnDisable()
    {
        receiveThread?.Abort();
        reader?.Close();
        client?.Close();
    }
}
