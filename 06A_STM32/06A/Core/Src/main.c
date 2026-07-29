/* USER CODE BEGIN Header */
/**
  ******************************************************************************
  * @file           : main.c
  * @brief          : Main program body
  ******************************************************************************
  * @attention
  *
  * Copyright (c) 2025 STMicroelectronics.
  * All rights reserved.
  *
  * This software is licensed under terms that can be found in the LICENSE file
  * in the root directory of this software component.
  * If no LICENSE file comes with this software, it is provided AS-IS.
  *
  ******************************************************************************
  */
/* USER CODE END Header */
/* Includes ------------------------------------------------------------------*/
#include "main.h"
#include "spi.h"
#include "usart.h"
#include "gpio.h"
#include "stdio.h"
#include "stdlib.h"
#include "math.h"
#include "arm_math.h"
#include "arm_const_structs.h"
#include "dma.h"
#include "lcd.h"
#include "data_deal.h"
#include "adc.h"
#include "dma.h"
#include "tim.h"
#define Length 1024

#ifndef PI
#define PI 3.14159265358979323846f
#endif
/* Private includes ----------------------------------------------------------*/
/* USER CODE BEGIN Includes */

/* USER CODE END Includes */

/* Private typedef -----------------------------------------------------------*/
/* USER CODE BEGIN PTD */

/* USER CODE END PTD */

/* Private define ------------------------------------------------------------*/
/* USER CODE BEGIN PD */
  uint8_t a[4]={0};
	uint8_t b=1;
	uint16_t c;
	uint8_t d=0;
  uint8_t mcu_spi_rx;
	uint16_t adc_index;
	uint8_t Lcd_String[21];
	uint16_t ADC_BUFF1_16[2048];
	uint16_t ADC_BUFF2_16[2048];
	uint16_t ADC1_BUFF_16[2048];
	uint16_t ADC3_BUFF_16[2048];
	float32_t fft_input_1[2048] = {0};
  float32_t fft_output_1[1024] = {0};
	float32_t fft_input_2[2048] = {0};
  float32_t fft_output_2[1024] = {0};
	float32_t fft_input1[2048] = {0};
  float32_t fft_output1[1024] = {0};
	float32_t fft_input2[2048] = {0};
  float32_t fft_output2[1024] = {0};
	float32_t Fmax_1;
  float32_t Fmax_2;
	float32_t Fmax1;
  float32_t Fmax2;
  uint32_t Amax_pos_1;
  uint32_t Amax_pos_2;
	uint32_t Amax_pos1;
  uint32_t Amax_pos2;
	uint8_t  usart_BUFF_8[1];
__IO uint8_t usart_con_flag ;
	uint8_t  flag;
	__IO uint8_t ADC1_con_flag ;
	uint8_t Lcd_String[21];
	float32_t tan_A;
	float32_t tan_B;
	float32_t Z_Angle = 0,Z_Modulus = 0,temp_angle = 0,temp_amgle_last = 0;
double phase;
double phase1;
double phase2; 
float HanNing[Length]={0};                                        
float fft_conv[2*Length-1]={0}; 
float32_t wave1[2048] = {0};
float32_t wave2[2048] = {0};
float32_t temp_buf[2048] = {0};  
/* USER CODE END PD */

/* Private macro -------------------------------------------------------------*/
/* USER CODE BEGIN PM */

/* USER CODE END PM */

/* Private variables ---------------------------------------------------------*/

/* USER CODE BEGIN PV */
void hanning_window(float *w)
{
    uint16_t n;
    for (n = 0; n < Length; n++)
    {
//        w[n] = 0.5 * (1 - cos(2 * PI * n / Length));
			w[n] = 0.5 * (1 - cos(2 * PI * n / Length));
    }
}

void convolve(float *w, float *y)
{
    int n, m;
    for (n = 0; n < 2 * Length - 1; n++) {
        y[n] = 0;
        for (m = 0; m < Length; m++) {
            if (n - m >= 0 && n - m < Length) {
                y[n] += w[m] * w[n - m];
            }
        }
    }
}

float sum(float *x, int n)
{
    int i;
    float s = 0;
    for (i = 0; i < n; i++) {
        s += x[i];
    }
    return s;
}

void normalize(float *x, int n) {
    float max_val = 0.0f;
    for (int i = 0; i < n; i++) {
        if (fabs(x[i]) > max_val) {  
            max_val = fabs(x[i]);
        }
    }
    
    if (max_val < 1e-6) {  
        return;
    }
    for (int i = 0; i < n; i++) {
        x[i] /= max_val;
    }
}

float Phase_atan(float32_t *inputSignal, uint32_t index) {
    float real = inputSignal[2*index];
    float imag = inputSignal[2*index+1];
    float angle = atan2(imag, real) * 180.0f / PI;
    return (angle < 0) ? angle + 360.0f : angle;
}

void signal_fixed_shift(float32_t *signal, int signal_len, int offset)
{
    if (offset == 0) return; 
		for (int i = 0; i < signal_len; i++)  temp_buf[i] = signal[i];
    for (int i = 0; i < signal_len; i++)
    {
        int src_idx = i - offset;  
        if (src_idx >= 0 && src_idx < signal_len) 
            signal[i] = temp_buf[src_idx];
        else
            signal[i] = 0.0f;  
    }
}

void AP_FFT1(void)
{
    for (int i = 0; i < 2*Length-1; i++)  //double length
    {
//        wave1[i]=(float32_t)(ADC_BUFF1_16[i]-2030)*0.0004866180048;
//        wave2[i]=(float32_t)(ADC_BUFF2_16[i]-2030)*0.0004866180048;
			wave1[i]=(float32_t)(ADC_BUFF1_16[i]-2039)*0.001002004008;
      wave2[i]=(float32_t)(ADC_BUFF2_16[i]-2039)*0.001002004008;
    }
		arm_max_f32(wave1, 2*Length-1, &Fmax_1, &Amax_pos_1);
		arm_max_f32(wave2, 2*Length-1, &Fmax_2, &Amax_pos_2);
		signal_fixed_shift(wave1, 2*Length-1, 1024-Amax_pos_1);  // 峰值移至中心
        signal_fixed_shift(wave2, 2*Length-1, 1024-Amax_pos_2);
		 for(int i = 0; i < 2*Length-1; i++)
    {
        wave1[i] = wave1[i] * fft_conv[i];    
        wave2[i] = wave2[i] * fft_conv[i];    
    }
	   for(int i = 0; i < Length; i++) {
        float w_front = HanNing[i];
        
        float w_rear = (i < Length-1) ? HanNing[Length-1-i] : 0;
        
        wave1[i] = wave1[i] * w_front + wave1[Length + i] * w_rear;
        wave2[i] = wave2[i] * w_front + wave2[Length + i] * w_rear;
				fft_input_1[i * 2] = wave1[i];
        fft_input_1[i * 2 + 1] = 0;
        fft_input_2[i * 2] = wave2[i];
        fft_input_2[i * 2 + 1] = 0;
    }
		
			arm_cfft_f32(&arm_cfft_sR_f32_len1024, fft_input_1, 0, 1);
      arm_cmplx_mag_f32(fft_input_1, fft_output_1, 1024);
		  arm_cfft_f32(&arm_cfft_sR_f32_len1024, fft_input_2, 0, 1);
      arm_cmplx_mag_f32(fft_input_2, fft_output_2, 1024);
		  fft_output_1[0] = 0;
      fft_output_2[0] = 0;
	   	fft_output_1[1] = 0;
      fft_output_2[1] = 0;
		  fft_output_1[2] = 0;
      fft_output_2[2] = 0;
		  fft_output_1[3] = 0;
      fft_output_2[3] = 0;
		  for(int h=0;h<Length;h++)
    {
        fft_output_1[h]/=Length/2;
        fft_output_2[h]/=Length/2;
    }
		arm_max_f32(fft_output_1, Length/2, &Fmax_1, &Amax_pos_1);
    arm_max_f32(fft_output_2, Length/2,&Fmax_2, &Amax_pos_2);
		phase1=Phase_atan(fft_input_1,Amax_pos_1);                    
		phase2=Phase_atan(fft_input_2,Amax_pos_2);
		phase=phase1-phase2;
		if(phase>180) phase = 360-phase;
		if(phase<-180) phase = phase+360;
//		phase=(phase1>phase2?(phase1-phase2):(phase2-phase1));
//    if(phase>180) phase = 360-phase;
	}

	void AP_FFT2(void)
{
    for (int i = 0; i < 2*Length-1; i++)  //double length
    {
        wave1[i]=(float32_t)(ADC_BUFF1_16[i]-2030)*0.0004866180048;
        wave2[i]=(float32_t)(ADC_BUFF2_16[i]-2030)*0.0004866180048;
    }
//		 for(int i = 0; i < 2*Length-1; i++)
//    {
//        wave1[i] = wave1[i] * fft_conv[i];    
//        wave2[i] = wave2[i] * fft_conv[i];    
//    }
	   for(int i = 0; i < Length; i++) {
//        float w_front = HanNing[i];
//        
//        float w_rear = (i < Length-1) ? HanNing[Length-1-i] : 0;
//        
//        wave1[i] = wave1[i] * w_front + wave1[Length + i] * w_rear;
//        wave2[i] = wave2[i] * w_front + wave2[Length + i] * w_rear;
				fft_input_1[i * 2] = wave1[i];
        fft_input_1[i * 2 + 1] = 0;
        fft_input_2[i * 2] = wave2[i];
        fft_input_2[i * 2 + 1] = 0;
    }
		
			arm_cfft_f32(&arm_cfft_sR_f32_len1024, fft_input_1, 0, 1);
      arm_cmplx_mag_f32(fft_input_1, fft_output_1, 1024);
		  arm_cfft_f32(&arm_cfft_sR_f32_len1024, fft_input_2, 0, 1);
      arm_cmplx_mag_f32(fft_input_2, fft_output_2, 1024);
		  fft_output_1[0] = 0;
      fft_output_2[0] = 0;
	   	fft_output_1[1] = 0;
      fft_output_2[1] = 0;
		  fft_output_1[2] = 0;
      fft_output_2[2] = 0;
		  fft_output_1[3] = 0;
      fft_output_2[3] = 0;
		  for(int h=0;h<Length;h++)
    {
        fft_output_1[h]/=Length/2;
        fft_output_2[h]/=Length/2;
    }
		arm_max_f32(fft_output_1, Length/2, &Fmax1, &Amax_pos1);
    arm_max_f32(fft_output_2, Length/2, &Fmax2, &Amax_pos2);
		phase1=Phase_atan(fft_input_1,Amax_pos1);                    
		phase2=Phase_atan(fft_input_2,Amax_pos2);;
		phase=(phase1>phase2?(phase1-phase2):(phase2-phase1));
    if(phase>180) phase = 360-phase;
	}
/* USER CODE END PV */

/* Private function prototypes -----------------------------------------------*/
void SystemClock_Config(void);
/* USER CODE BEGIN PFP */

/* USER CODE END PFP */

/* Private user code ---------------------------------------------------------*/
/* USER CODE BEGIN 0 */

/* USER CODE END 0 */

/**
  * @brief  The application entry point.
  * @retval int
  */
int main(void)
{

  /* USER CODE BEGIN 1 */
  /* USER CODE END 1 */

  /* MCU Configuration--------------------------------------------------------*/

  /* Reset of all peripherals, Initializes the Flash interface and the Systick. */
  HAL_Init();

  /* USER CODE BEGIN Init */

  /* USER CODE END Init */

  /* Configure the system clock */
  SystemClock_Config();

  /* USER CODE BEGIN SysInit */

  /* USER CODE END SysInit */

  /* Initialize all configured peripherals */
  MX_GPIO_Init();
	MX_DMA_Init();
  MX_SPI1_Init();
	MX_ADC1_Init();
  MX_TIM3_Init();
	MX_ADC3_Init();
  MX_USART1_UART_Init();
	LCD_Init();
  LCD_Fill(0,0,LCD_W,LCD_H,BLACK);
  /* USER CODE BEGIN 2 */
  /* Handoff map:
   * - USART1 DMA keeps one-byte command/status reception alive.
   * - ADC1/ADC3 DMA collect local analog channels for FFT/reference checks.
   * - SPI1 reads the FPGA 24-bit sample frame when PA3 reports data ready.
   * - The Hanning/convolution buffers are prepared once before the main loop.
   */
  HAL_UART_Receive_DMA(&huart1,(uint8_t*)usart_BUFF_8 ,1);
	HAL_ADC_Start_DMA(&hadc1, (uint32_t *)ADC1_BUFF_16, 2048);
  HAL_ADC_Start_DMA(&hadc3, (uint32_t *)ADC3_BUFF_16, 2048);
	HAL_TIM_Base_Start(&htim3); 
	hanning_window(HanNing);
  convolve(HanNing,fft_conv);
  normalize(fft_conv,2*Length-1);
  /* USER CODE END 2 */

  /* Infinite loop */
  /* USER CODE BEGIN WHILE */
  while (1)
  {
        /* Main runtime path:
         * 1. PA3 acts as the FPGA data-ready level.
         * 2. When ready, STM32 pulls PA4 low and reads one SPI frame.
         * 3. The 24-bit payload is split into two 12-bit ADC channels.
         * 4. Later code runs FFT/phase/impedance calculations and updates LCD.
         */
		if(HAL_GPIO_ReadPin(GPIOA, GPIO_PIN_3) == GPIO_PIN_RESET) mcu_spi_rx=0;
		if(HAL_GPIO_ReadPin(GPIOA, GPIO_PIN_3) == GPIO_PIN_SET)   mcu_spi_rx=1;
	  if(!mcu_spi_rx) adc_index=0;
		if(mcu_spi_rx)
		{
			if (HAL_SPI_GetState(&hspi1) == HAL_SPI_STATE_READY)
			{
			HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_RESET);
			HAL_SPI_Receive(&hspi1,a,4,1000);
			HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET);
		  /* 修复: 24位帧(A[11:0]+B[11:0])跨字节边界正确拆分 */
		  ADC_BUFF1_16[adc_index] = (a[0] << 4) | (a[1] >> 4);
			ADC_BUFF2_16[adc_index] = ((a[1] & 0x0F) << 8) | a[2];
			adc_index++;
			} 
		}
		
		if(adc_index==2048)
		{
			adc_index=0;
		  AP_FFT1();
			for(uint16_t i=0;i<1024;i++) printf("%d,%d\n",ADC_BUFF2_16[i],ADC_BUFF1_16[i]);
//			for(uint16_t i=0;i<1024;i++) printf("%.5f,%d\n",fft_output_1[i],i);
//		  printf("%.5f,%.5f,%.5f,%.5f,%.5f\n",fft_output_1[20]*2.0f,fft_output_1[40]*2.0f,fft_output_1[60]*2.0f,fft_output_1[80]*2.0f,fft_output_1[100]*2.0f);
//			printf("%.5f,%.5f,%.5f,%.5f,%.5f\n",fft_output_1[20]*4.0f,fft_output_1[40]*4.0f,fft_output_1[60]*4.0f,fft_output_1[80]*4.0f,fft_output_1[100]*4.0f);
//	    printf("%.4f,%.4f,%d,%d\n",Fmax_1*2,Fmax_2*2,Amax_pos_1,Amax_pos_2);
			Z_Angle = angle_calculate(Fmax_2, Fmax_1, phase);
			Z_Modulus = modulus_calculate(Fmax_2, Fmax_1, phase);
			sprintf((char *)Lcd_String, "Re:%.6f",(float32_t)(1000.0f /Z_Modulus * arm_cos_f32(Z_Angle*PI/180.0f)));
			LCD_ShowString(0,20,Lcd_String,WHITE,BLACK,16,0);
			
      sprintf((char *)Lcd_String, "Im:%.6f",(float32_t)(1000.0f /Z_Modulus * arm_sin_f32(Z_Angle*PI/180.0f)));
			LCD_ShowString(0,40,Lcd_String,WHITE,BLACK,16,0); 
			
      sprintf((char *)Lcd_String, "Y:%.6f",(float32_t)(1000.0f / Z_Modulus));
			LCD_ShowString(0,60,Lcd_String,WHITE,BLACK,16,0); 
			
      sprintf((char *)Lcd_String, "angle:%.6f",-Z_Angle);
			LCD_ShowString(0,80,Lcd_String,WHITE,BLACK,16,0); 
			
//      sprintf((char *)Lcd_String, "temp_angle:%.6f",phase);
//			LCD_ShowString(0,100,Lcd_String,WHITE,BLACK,16,0); 			
		}
//		
//		 if(ADC1_con_flag==1)
//		{
////			HAL_TIM_Base_Stop(&htim3);
//			ADC1_con_flag=0;
//			AP_FFT2();
//			printf("%.6f\n",phase);
//		}
		

	}
    //
		if(usart_con_flag==1)
		{
			usart_con_flag=0;
			if(usart_BUFF_8[0]=='A') b=1;		
			else if(usart_BUFF_8[0]=='B') b=2;
			else  b=0;
		  HAL_UART_Receive_DMA(&huart1,(uint8_t*)usart_BUFF_8 ,1);
			if (HAL_SPI_GetState(&hspi1) == HAL_SPI_STATE_READY)
		{
			HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_RESET);
			HAL_SPI_Transmit(&hspi1,&b,1,1000);
			HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET);
		} 
		}	
		
		
		
	
	

    /* USER CODE BEGIN 3 */

  /* USER CODE END 3 */
}

/**
  * @brief System Clock Configuration
  * @retval None
  */
void SystemClock_Config(void)
{
  RCC_OscInitTypeDef RCC_OscInitStruct = {0};
  RCC_ClkInitTypeDef RCC_ClkInitStruct = {0};

  /** Configure the main internal regulator output voltage
  */
  __HAL_RCC_PWR_CLK_ENABLE();
  __HAL_PWR_VOLTAGESCALING_CONFIG(PWR_REGULATOR_VOLTAGE_SCALE1);

  /** Initializes the RCC Oscillators according to the specified parameters
  * in the RCC_OscInitTypeDef structure.
  */
  RCC_OscInitStruct.OscillatorType = RCC_OSCILLATORTYPE_HSE;
  RCC_OscInitStruct.HSEState = RCC_HSE_ON;
  RCC_OscInitStruct.PLL.PLLState = RCC_PLL_ON;
  RCC_OscInitStruct.PLL.PLLSource = RCC_PLLSOURCE_HSE;
  RCC_OscInitStruct.PLL.PLLM = 4;
  RCC_OscInitStruct.PLL.PLLN = 168;
  RCC_OscInitStruct.PLL.PLLP = RCC_PLLP_DIV2;
  RCC_OscInitStruct.PLL.PLLQ = 4;
  if (HAL_RCC_OscConfig(&RCC_OscInitStruct) != HAL_OK)
  {
    Error_Handler();
  }

  /** Initializes the CPU, AHB and APB buses clocks
  */
  RCC_ClkInitStruct.ClockType = RCC_CLOCKTYPE_HCLK|RCC_CLOCKTYPE_SYSCLK
                              |RCC_CLOCKTYPE_PCLK1|RCC_CLOCKTYPE_PCLK2;
  RCC_ClkInitStruct.SYSCLKSource = RCC_SYSCLKSOURCE_PLLCLK;
  RCC_ClkInitStruct.AHBCLKDivider = RCC_SYSCLK_DIV1;
  RCC_ClkInitStruct.APB1CLKDivider = RCC_HCLK_DIV4;
  RCC_ClkInitStruct.APB2CLKDivider = RCC_HCLK_DIV2;

  if (HAL_RCC_ClockConfig(&RCC_ClkInitStruct, FLASH_LATENCY_5) != HAL_OK)
  {
    Error_Handler();
  }
}

/* USER CODE BEGIN 4 */

/* USER CODE END 4 */

/**
  * @brief  This function is executed in case of error occurrence.
  * @retval None
  */
void Error_Handler(void)
{
  /* USER CODE BEGIN Error_Handler_Debug */
  /* User can add his own implementation to report the HAL error return state */
  __disable_irq();
  while (1)
  {
  }
  /* USER CODE END Error_Handler_Debug */
}

#ifdef  USE_FULL_ASSERT
/**
  * @brief  Reports the name of the source file and the source line number
  *         where the assert_param error has occurred.
  * @param  file: pointer to the source file name
  * @param  line: assert_param error line source number
  * @retval None
  */
void assert_failed(uint8_t *file, uint32_t line)
{
  /* USER CODE BEGIN 6 */
  /* User can add his own implementation to report the file name and line number,
     ex: printf("Wrong parameters value: file %s on line %d\r\n", file, line) */
  /* USER CODE END 6 */
}
#endif /* USE_FULL_ASSERT */
