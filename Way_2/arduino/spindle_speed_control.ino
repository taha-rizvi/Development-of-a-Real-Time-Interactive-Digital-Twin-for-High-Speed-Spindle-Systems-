#include <Wire.h>
#include <Adafruit_MCP4725.h>

Adafruit_MCP4725 dac;

const int TRIGGER_PIN = 7;
float currentSpeed = 0;

void setup()
{
    Serial.begin(9600);
    pinMode(TRIGGER_PIN, INPUT);
    dac.begin(0x60);
    dac.setVoltage(0, false);
    Serial.println("Arduino Ready");
}

void loop()
{
    int triggered = digitalRead(TRIGGER_PIN);

    if (triggered == HIGH)
    {
        if (Serial.available() > 0)
        {
            String cmd = Serial.readStringUntil('\n');
            cmd.trim();

            if (cmd.startsWith("SPEED:"))
            {
                currentSpeed = cmd.substring(6).toFloat();
                currentSpeed = constrain(currentSpeed, 0.0, 100.0);
                Serial.print("Speed set to: ");
                Serial.println(currentSpeed);
            }
        }

        uint16_t dacVal = (uint16_t)((currentSpeed / 100.0) * 4095);
        dac.setVoltage(dacVal, false);
    }
    else
    {
        dac.setVoltage(0, false);
        currentSpeed = 0;
    }
}