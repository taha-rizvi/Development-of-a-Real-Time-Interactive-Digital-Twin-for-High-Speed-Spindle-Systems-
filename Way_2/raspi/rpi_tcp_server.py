import socket
import serial
import time
import RPi.GPIO as GPIO

# GPIO Setup
FWD_PIN = 17
GPIO.setmode(GPIO.BCM)
GPIO.setup(FWD_PIN, GPIO.OUT)
GPIO.output(FWD_PIN, GPIO.LOW)

# Arduino Setup
arduino = serial.Serial('/dev/ttyACM0', 9600, timeout=1)
time.sleep(2)
print("Arduino connected")

def send_arduino(cmd):
    arduino.write(f"{cmd}\n".encode())
    time.sleep(0.3)

# TCP Server
HOST = "0.0.0.0"
PORT = 5001

server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind((HOST, PORT))
server.listen(5)

print("=" * 40)
print("RPi Spindle TCP Server Running")
print(f"Port: {PORT}")
print("=" * 40)

while True:
    conn, addr = server.accept()
    print(f"Connected: {addr}")
    try:
        msg = conn.recv(1024).decode().strip()
        print(f"Received: {msg}")

        if msg == "start":
            GPIO.output(FWD_PIN, GPIO.LOW)
            conn.send(b"ACK start")

        elif msg == "stop":
            GPIO.output(FWD_PIN, GPIO.HIGH)
            send_arduino("SPEED:0")
            conn.send(b"ACK stop")

        elif msg.startswith("SPEED:"):
            send_arduino(msg)
            conn.send(f"ACK {msg}".encode())

        else:
            conn.send(b"UNKNOWN")

    except Exception as e:
        print("Error:", e)
    conn.close()