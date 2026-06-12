using UnityEngine;
using System.Net.Sockets;
using System.IO;
using System.Threading;
using System.Collections.Generic;

public class RawDataReceiver : MonoBehaviour
{
    public float vibrationScale = 0.00005f;
    public float freq = 10f;

    TcpClient client;
    StreamReader reader;
    Thread receiveThread;

    Queue<float> samples = new Queue<float>();

    Vector3 startPos;
    float lastValue = 0f;  // holds last known vibration

    void Start()
    {
        startPos = transform.localPosition;

        client = new TcpClient("127.0.0.1", 5000);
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

                string[] values = line.Split(',');
                lock (samples)
                {
                    foreach (string s in values)
                    {
                        if (float.TryParse(s, out float v))
                            samples.Enqueue(v);
                    }
                }
            }
        }
        catch (System.Exception e)
        {
            Debug.LogError($"ReceiveLoop died: {e.Message}");
        }
    }

    void Update()
    {
        // Only update position when new data exists
        // Otherwise keep last known value
        lock (samples)
        {
            if (samples.Count > 0)
                lastValue = samples.Dequeue();
            Debug.Log(lastValue);
        }

        // Position — uses lastValue (never snaps to 0)
        transform.localPosition =
            startPos + new Vector3(lastValue * vibrationScale, 0, 0);

        // Rotation — runs EVERY frame regardless of data
        // Time.deltaTime ensures smooth consistent spin
        transform.Rotate(
            Vector3.right,
            freq * 360f * Time.deltaTime,  // freq rotations per second
            Space.Self
        );

        
    }

    void OnApplicationQuit()
    {
        receiveThread?.Abort();
        reader?.Close();
        client?.Close();
    }
}