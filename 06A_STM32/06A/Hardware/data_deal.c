#include "data_deal.h"


float32_t angle_calculate(float32_t m_a, float32_t m_b, float32_t angle)
{
  return (angle + 180.0f / PI * atanf(m_b * arm_sin_f32(angle * PI / 180.0f) / (m_a - m_b * arm_cos_f32(angle * PI / 180.0f))));
}

float32_t modulus_calculate(float32_t m_a, float32_t m_b, float32_t angle)
{
  return (1000.0f * m_b / powf(powf((m_a - m_b * arm_cos_f32(angle * PI / 180.0f)), 2.0f) + powf(m_b * arm_sin_f32(angle * PI / 180.0f), 2.0f), 0.5f));
}


//14950,100,818,1000