import serial
import socket
import time

SERIAL_PORT = 'COM21'
BAUD_RATE = 115200
TCP_PORT = 5001  # different port from your MATLAB one (5000)

ser = serial.Serial(SERIAL_PORT, BAUD_RATE, timeout=1)
time.sleep(2)  # wait for Arduino reset

server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
server.bind(('127.0.0.1', TCP_PORT))
server.listen(1)
print("Waiting for Unity to connect...")

conn, addr = server.accept()
print(f"Unity connected from {addr}")

while True:
    try:
        line = ser.readline().decode('utf-8').strip()
        
        if line.startswith("Temperature = "):
            temp = line.replace("Temperature = ", "")
            conn.sendall((temp + "\n").encode('utf-8'))
            print(f"Sent: {temp}")
    except Exception as e:
        print(f"Error: {e}")
        break

ser.close()
conn.close()