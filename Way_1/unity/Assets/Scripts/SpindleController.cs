using UnityEngine;
using System.Net.Sockets;
using System.IO;

public class SpindleTest : MonoBehaviour
{
    public string rpiIP = "172.20.10.3";
    public int rpiPort = 5001;

    // Button Functions
    public void StartSpindle() => SendCommand("start");
    public void StopSpindle() => SendCommand("stop");
    public void Speed25() => SendCommand("SPEED:25");
    public void Speed50() => SendCommand("SPEED:50");
    public void Speed75() => SendCommand("SPEED:75");
    public void Speed100() => SendCommand("SPEED:100");

    // Keyboard Controls
    void Update()
    {
        if (Input.GetKeyDown(KeyCode.S)) StartSpindle();
        if (Input.GetKeyDown(KeyCode.X)) StopSpindle();
        if (Input.GetKeyDown(KeyCode.Alpha1)) Speed25();
        if (Input.GetKeyDown(KeyCode.Alpha2)) Speed50();
        if (Input.GetKeyDown(KeyCode.Alpha3)) Speed75();
        if (Input.GetKeyDown(KeyCode.Alpha4)) Speed100();
    }

    public void SendCommand(string cmd)
    {
        try
        {
            TcpClient client = new TcpClient(rpiIP, rpiPort);
            StreamWriter writer = new StreamWriter(client.GetStream());
            StreamReader reader = new StreamReader(client.GetStream());

            writer.WriteLine(cmd);
            writer.Flush();

            string response = reader.ReadLine();
            Debug.Log($"Sent: {cmd} | Response: {response}");

            client.Close();
        }
        catch (System.Exception e)
        {
            Debug.LogError($"TCP Error: {e.Message}");
        }
    }
}