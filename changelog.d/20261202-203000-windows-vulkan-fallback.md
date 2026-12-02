type: Fixed

**Windows startup on GPUs without Direct3D 12 Shader Model 6.9.** Tower now chooses between Direct3D 12 and Vulkan before creating the main window so laptops with Vulkan 1.3 (such as AMD Vega 7) fall back to Vulkan cleanly, and shows a native Windows error dialog if startup fails without a console.
