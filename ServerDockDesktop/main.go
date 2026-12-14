//go:build windows || linux

package main

import (
	"embed"
	"io/fs"
	"log"
	"os"
	"slices"

	"github.com/elovria/serverdock/ServerDockDesktop/internal/core"
	"github.com/wailsapp/wails/v3/pkg/application"
)

//go:embed all:frontend/dist
var frontend embed.FS

func main() {
	store, err := core.OpenStore()
	if err != nil {
		log.Fatal(err)
	}
	service := newDesktop(store, slices.Contains(os.Args[1:], "--demo"))
	assets, err := fs.Sub(frontend, "frontend/dist")
	if err != nil {
		log.Fatal(err)
	}
	icon, _ := fs.ReadFile(assets, "icon.png")
	app := application.New(application.Options{
		Name:        "ServerDock",
		Description: "Monitor Linux servers, open SSH terminals and transfer files over SFTP.",
		Icon:        icon,
		Services:    []application.Service{application.NewService(service)},
		Linux:       application.LinuxOptions{ApplicationID: "io.github.elovria.ServerDock"},
		Assets:      application.AssetOptions{Handler: application.BundledAssetFileServer(assets), DisableLogging: true},
		OnShutdown:  service.shutdown,
	})
	window := app.Window.NewWithOptions(application.WebviewWindowOptions{
		Title: "ServerDock", URL: "/", Width: 1190, Height: 800, MinWidth: 780, MinHeight: 540,
		ZoomControlEnabled: true,
	})
	service.dialogs = dialogs{
		choose: func(hidden bool) (string, error) {
			return app.Dialog.OpenFile().AttachToWindow(window).CanChooseFiles(true).ShowHiddenFiles(hidden).PromptForSingleSelection()
		},
		save: func(name string) (string, error) {
			return app.Dialog.SaveFile().AttachToWindow(window).SetFilename(name).PromptForSingleSelection()
		},
		copy: app.Clipboard.SetText,
	}
	if err = app.Run(); err != nil {
		log.Fatal(err)
	}
}
