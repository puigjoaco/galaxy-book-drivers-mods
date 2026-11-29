obj-m += ov02e10.o

# The set_fmt client-info argument was added after Linux 7.0.
ifneq ($(shell grep -qs 'struct v4l2_subdev_client_info' $(srctree)/include/media/v4l2-subdev.h && echo yes),)
ccflags-y += -DOV02E10_HAS_CLIENT_INFO
endif

.PHONY: clean
clean:
	$(RM) *.o *.ko *.mod *.mod.c Module.symvers modules.order .*.cmd
