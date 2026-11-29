// SPDX-License-Identifier: GPL-3.0-or-later
//
// ppp_enable for Windows: switches on Konami's PS2 ParaParaParadise controller (USB 0507:0011).
// The controller reports nothing until it gets output report 0x03 with report ID 0
// (Tatsh/pppps2pc: constants.py ENABLE_MAGIC_BYTES, kernel/hid-konami-ppp.c). ppp_enable.c is
// the MiSTer (Linux) version.
//
// The report goes as the Linux driver sends it, a SET_REPORT control request
// (HidD_SetOutputReport). Where that is refused it falls back to WriteFile, which the HID class
// driver sends on the interrupt OUT endpoint when the device has one.
//
//   ppp_enable          enable every controller attached now, then exit
//   ppp_enable -d       stay running, enabling each controller as it is attached
//
// Build: build_win.sh (clang, MSVC target, static CRT).

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>
#include <setupapi.h>
#include <hidsdi.h>
#include <hidpi.h>

#define PPP_VID   0x0507
#define PPP_PID   0x0011
#define MAX_NODES 32

struct node {
	char path[512];
};

static int is_ppp(const char *path)
{
	// no access rights: attributes are readable even while another program has the device open
	HANDLE h = CreateFileA(path, 0, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
	if (h == INVALID_HANDLE_VALUE) {
		return 0;
	}
	HIDD_ATTRIBUTES a;
	a.Size = sizeof(a);
	int found = HidD_GetAttributes(h, &a) && a.VendorID == PPP_VID && a.ProductID == PPP_PID;
	CloseHandle(h);
	return found;
}

static const char *err_text(DWORD e)
{
	static char buf[256];
	DWORD n = FormatMessageA(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL, e, 0, buf,
	                         sizeof(buf), NULL);
	while (n > 0 && (buf[n - 1] == '\r' || buf[n - 1] == '\n' || buf[n - 1] == '.')) {
		n--;
	}
	buf[n] = 0;
	if (n == 0) {
		snprintf(buf, sizeof(buf), "error %lu", (unsigned long)e);
	}
	return buf;
}

static int enable(const char *path)
{
	HANDLE h = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
	                       OPEN_EXISTING, 0, NULL);
	if (h == INVALID_HANDLE_VALUE) {
		h = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
	}
	if (h == INVALID_HANDLE_VALUE) {
		printf("ppp_enable: %s: %s\n", path, err_text(GetLastError()));
		return -1;
	}

	// Windows wants the report at the length the descriptor gives, report ID first
	ULONG len = 2;
	PHIDP_PREPARSED_DATA pp;
	if (HidD_GetPreparsedData(h, &pp)) {
		HIDP_CAPS caps;
		if (HidP_GetCaps(pp, &caps) == HIDP_STATUS_SUCCESS && caps.OutputReportByteLength > len) {
			len = caps.OutputReportByteLength;
		}
		HidD_FreePreparsedData(pp);
	}
	unsigned char *rep = calloc(1, len);
	if (!rep) {
		CloseHandle(h);
		return -1;
	}
	rep[0] = 0x00;
	rep[1] = 0x03;

	int ret = -1;
	if (HidD_SetOutputReport(h, rep, len)) {
		printf("ppp_enable: %s enabled (SET_REPORT)\n", path);
		ret = 0;
	} else {
		DWORD err = GetLastError();
		char set_err[256];
		snprintf(set_err, sizeof(set_err), "%s", err_text(err));
		DWORD wrote = 0;
		if (WriteFile(h, rep, len, &wrote, NULL) && wrote == len) {
			printf("ppp_enable: %s enabled (WriteFile; SET_REPORT: %s)\n", path, set_err);
			ret = 0;
		} else {
			printf("ppp_enable: %s failed (SET_REPORT: %s, WriteFile: %s)\n", path, set_err,
			       err_text(GetLastError()));
		}
	}
	free(rep);
	CloseHandle(h);
	return ret;
}

// One pass over the present HID interfaces: enables each controller not in seen[], and leaves
// seen[] holding the controllers enabled and still present. A controller unplugged between passes
// drops out of seen[] and is enabled again when it returns. Returns how many it enabled; *found
// counts the controller interfaces present.
static int scan(struct node *seen, int *nseen, int *found)
{
	struct node now[MAX_NODES];
	int nnow = 0;
	int done = 0;
	GUID guid;

	*found = 0;
	HidD_GetHidGuid(&guid);
	HDEVINFO set = SetupDiGetClassDevsA(&guid, NULL, NULL, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
	if (set == INVALID_HANDLE_VALUE) {
		*nseen = 0;
		return 0;
	}

	SP_DEVICE_INTERFACE_DATA ifd;
	ifd.cbSize = sizeof(ifd);
	for (DWORD i = 0; nnow < MAX_NODES && SetupDiEnumDeviceInterfaces(set, NULL, &guid, i, &ifd); i++) {
		DWORD need = 0;
		SetupDiGetDeviceInterfaceDetailA(set, &ifd, NULL, 0, &need, NULL);
		if (need == 0) {
			continue;
		}
		SP_DEVICE_INTERFACE_DETAIL_DATA_A *det = malloc(need);
		if (!det) {
			continue;
		}
		det->cbSize = sizeof(*det);
		if (!SetupDiGetDeviceInterfaceDetailA(set, &ifd, det, need, NULL, NULL) ||
		    strlen(det->DevicePath) >= sizeof(now[0].path) || !is_ppp(det->DevicePath)) {
			free(det);
			continue;
		}
		(*found)++;

		int old = 0;
		for (int k = 0; k < *nseen; k++) {
			if (!strcmp(seen[k].path, det->DevicePath)) {
				old = 1;
				break;
			}
		}

		// an interface whose enable failed is retried on the next pass
		if (old || enable(det->DevicePath) == 0) {
			snprintf(now[nnow].path, sizeof(now[nnow].path), "%s", det->DevicePath);
			nnow++;
			if (!old) {
				done++;
			}
		}
		free(det);
	}
	SetupDiDestroyDeviceInfoList(set);

	memcpy(seen, now, sizeof(now[0]) * nnow);
	*nseen = nnow;
	return done;
}

int main(int argc, char **argv)
{
	static struct node seen[MAX_NODES];
	int nseen = 0;
	int found = 0;
	int daemon = argc > 1 && !strcmp(argv[1], "-d");

	setvbuf(stdout, NULL, _IONBF, 0);

	if (!daemon) {
		int n = scan(seen, &nseen, &found);
		if (found == 0) {
			printf("ppp_enable: no ParaParaParadise controller (0507:0011) attached\n");
		}
		return n > 0 ? 0 : 1;
	}

	printf("ppp_enable: waiting for controllers (Ctrl+C to stop)\n");
	for (;;) {
		scan(seen, &nseen, &found);
		Sleep(1000);
	}
}
