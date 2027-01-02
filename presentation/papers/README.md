# Reference IEEE Papers — Access & Metric Extraction Tracker

All three recommended IEEE papers were checked via CrossRef and Semantic Scholar APIs on `2027-01-02`. All three are **closed-access** on IEEE Xplore (`isOpenAccess: false`), so their full-text PDFs were **not** automatically downloaded (no paywall bypass or shadow libraries used).

To extract exact hardware numbers (LUTs, FFs/slices, ASIC area, power, f_max, timing slack, latency) into the presentation, place your legally obtained PDF copies (e.g., via institutional IEEE Xplore access) in this directory using the suggested filenames below and ask the assistant to run extraction.

| Suggested Filename | Citation | DOI | OA Status | Verified Quantitative Metrics So Far |
|---|---|---|---|---|
| `raju_2025_icicsp_mpcu.pdf` | Raju, S., Wu, S., & Wang, N. (2025). *Design and Implementation of a Multi-Protocol Converter Supporting SPI, I2C, and UART Interfaces.* 2025 8th IEEE ICICSP, pp. 677–681. | `10.1109/ICICSP66564.2025.11338395` | CLOSED (IEEE Xplore) | **99.3% ATPG test coverage** (verified verbatim from Semantic Scholar abstract). Area, power, slack, node, freq: *pending PDF*. |
| `trehan_2024_dicct_mpcu.pdf` | Trehan, M., Kumar, P., & Gaur, N. (2024). *Design and Analysis of Multi-Protocol Conversion Unit for SPI, I2C and UART.* 2024 2nd IEEE DICCT, pp. 324–329. | `10.1109/DICCT61038.2024.10533106` | CLOSED (IEEE Xplore) | 8-bit conversion, `COSE` protocol select (verified from abstract). FPGA part, LUTs, FFs, freq, delay: *pending PDF*. |
| `oudjida_2009_icecs_i2c_spi.pdf` | Oudjida, A. K., Berrandjia, M. L., Tiar, R., Liacha, A., & Tahraoui, K. (2009). *FPGA implementation of I²C & SPI protocols: A comparative study.* 2009 16th IEEE ICECS, pp. 507–510. | `10.1109/ICECS.2009.5410881` | CLOSED (IEEE Xplore) | Abstract publisher-elided on Semantic Scholar (90 citations). Secondary summaries cite ~25% I²C area overhead vs. SPI — *unverified until primary PDF is read*. |

## Target IEEE Xplore Pages
- https://doi.org/10.1109/ICICSP66564.2025.11338395
- https://doi.org/10.1109/DICCT61038.2024.10533106
- https://doi.org/10.1109/ICECS.2009.5410881

## Verified Abstracts (Semantic Scholar API)

### Raju et al. (2025)
> This paper presents the design and ASIC implementation of a Multi-Protocol Conversion Unit (MPCU) enabling seamless data transfer across SPI, I2C, and UART communication ports. These protocols have incompatible signaling mechanisms, data formats, and timing models, making real-time conversion challenging in embedded systems. The proposed MPCU, implemented using Verilog HDL and synthesized using industry-standard tools, supports N-byte transfers, dynamic protocol selection using a Conversion Select (COSE) signal, and handles both single- and multi-byte transmission. The design achieves 99.3% ATPG test coverage and is optimized for low power, timing slack, and compact area. This real-time hardware-based protocol bridge eliminates the need for software conversion, making it suitable for SoC, IoT, and FPGA-based embedded applications.

### Trehan et al. (2024)
> In this research paper, The Multi-Protocol Conversion Unit (MPCU) is designed and simulated using Hardware Descriptive Language (HDL). This unit acts like a bridge and can perform data communication between three different protocol sets which are among the most prevalent methods used for serial communication of data. The following protocols are Serial Peripheral Interface (SPI), Inter Integrated Circuit (I2C), and Universal Asynchronous Receiver Transmitter (UART). The designed conversion module will take input from any of the three different protocols along with a value of Conversion Select (COSE) input. In accordance with the input value of COSE, the data will be transferred from the data bus that is within the MPCU module to any one of the three protocols slave. Which will in turn convert the received data and produce the 8-bit output data at the end. Thus, in terms of prototyping devices if there is a need for receiving data from any of the protocols and to send that data onto a slave based on different protocols there is no need for the data to be processed by the microprocessor or microcontroller. It is possible when data is received by the MPCU module and sent to the receiving slave just by changing the value of COSE. The simulation of this MPCU shows that conversion is feasible between masters of the three protocols and their slaves, and it has a wide range of applications in research and development as well as device prototyping devices. Moreover, it helps the Microcontroller to do other tasks without making it process data for the conversions. This unit could be modified further to convert data received by slaves so that it can be sent to the other slaves based on different protocols connected to the MPCU.

### Oudjida et al. (2009)
> Publisher-elided on Semantic Scholar (DOI: `10.1109/ICECS.2009.5410881`).
