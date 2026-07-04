#include "fft.h"

uint16_t adc_buff[2 * FFT_SIZE] = {0};
float32_t fft_input[2 * FFT_SIZE] = {0}, fft_output[FFT_SIZE] = {0},tan_A = 0,tan_B = 0;

void fft_init(uint8_t Frequency)
{
  
  switch (Frequency)
  {
  case Freq_1kHz:
    __HAL_TIM_SET_PRESCALER(&htim3, Prc_Num_1kHz);
    __HAL_TIM_SetAutoreload(&htim3, Arr_Num_1kHz);
    break;

  case Freq_10kHz:
    __HAL_TIM_SET_PRESCALER(&htim3, Prc_Num_10kHz);
    __HAL_TIM_SetAutoreload(&htim3, Arr_Num_10kHz);
    break;

  default:
    break;
  }
	
  HAL_ADC_Start_DMA(&hadc3, (uint32_t *)adc_buff, 2 * FFT_SIZE);
	HAL_TIM_Base_Start(&htim3);
	
}

void fft_calculate_voltage_A(void)
{
  for (uint16_t i = 0; i < FFT_SIZE; i++)
  {
    fft_input[2 * i] = (float32_t)(adc_buff[2 * i] * 3.3f / 4096.0f);
    fft_input[2 * i + 1] = 0;
  }

  arm_cfft_f32(&arm_cfft_sR_f32_len2048, fft_input, 0, 1);
	tan_A = fft_input[1025] / fft_input[1024];
  arm_cmplx_mag_f32(fft_input, fft_output, FFT_SIZE);
}

void fft_calculate_voltage_B(void)
{
  for (uint16_t i = 0; i < FFT_SIZE; i++)
  {
    fft_input[2 * i] = (float32_t)(adc_buff[2 * i + 1] * 3.3f / 4096.0f);
    fft_input[2 * i + 1] = 0;
  }

  arm_cfft_f32(&arm_cfft_sR_f32_len2048, fft_input, 0, 1);
	tan_B = fft_input[1025] / fft_input[1024];
  arm_cmplx_mag_f32(fft_input, fft_output, FFT_SIZE);
}

void fft_get_result(float32_t *voltage_A, float32_t *voltage_B, uint8_t Freq)
{
  switch (Freq)
  {
  case Freq_1kHz:
    fft_calculate_voltage_A();
    *voltage_A = fft_output[512];

    fft_calculate_voltage_B();
    *voltage_B = fft_output[512];
    break;
  case Freq_10kHz:
    fft_calculate_voltage_A();
    *voltage_A = fft_output[512];

    fft_calculate_voltage_B();
    *voltage_B = fft_output[512];
    break;

  default:
    break;
  }
}
