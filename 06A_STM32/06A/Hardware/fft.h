#ifndef __VOLTAGE_RMS
#define __VOLTAGE_RMS

#include "main.h"
#include "tim.h"
#include "adc.h"
#include "arm_math.h"
#include "arm_const_structs.h"
#include "stm32f4xx_it.h"

#define FFT_SIZE 2048u //采样点个数

// #define Prc_Num_100Hz 419u //512
// #define Arr_Num_100Hz 249u

// #define Prc_Num_300Hz 419u //1535,1536,1537
// #define Arr_Num_300Hz 249u

// #define Prc_Num_1kHz 41u
// #define Arr_Num_1kHz 124u //256

// #define Prc_Num_3kHz 41u
// #define Arr_Num_3kHz 83u //515,516,517

// #define Prc_Num_10kHz 41u //512
// #define Arr_Num_10kHz 24u

 #define Prc_Num_1kHz 83u
 #define Arr_Num_1kHz 249u //256

 #define Prc_Num_10kHz 83u //512
 #define Arr_Num_10kHz 24u

extern enum Freq_Select{Freq_1kHz = 0,Freq_10kHz = 1}Freq_Select;
extern float32_t fft_input[2 * FFT_SIZE], fft_output[FFT_SIZE],angle[FFT_SIZE],tan_A,tan_B;

void fft_init(uint8_t Frequency);
void fft_calculate_voltage_A(void);
void fft_calculate_voltage_B(void);
void fft_get_result(float32_t* voltage_A,float32_t* voltage_B,uint8_t Freq);

#endif
