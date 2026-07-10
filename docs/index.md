# Welcome to the RIAI MkDocs documentation server

The purpose of this site is to allow easy browsing and searching of IAC docs. 




!!! tip "Coming soon"
    Of course ultimately we may end up with an Agent able to provide this info on demand. But for now...


## How to access the site

The site is served as a github page off this repo -  [github](https://Accenture-NEU.github.io/312826_Infrastructure/) - and of course requires the full ESO to get there.  

A github workflow builds the site on pushes to dev (only), when the push involves changes to doc files.


## Adding/ Updating the site

`mkdocs.yml` makes it fairly clear how to do this. Just note the following:

### file locations

The only wrinkle is that the docs need to sit below a specific folder below root. In our case we are using `docs`. Relative paths to such files are not possible, so instead use symbolic links and commit those to git. You probably can't easily do that in Windows but it is fine on other platforms, and more importantly works on the Github build.

### local preview

Since the workflow is (sensibly) blocked from deploying the site on non-dev branches simply run the local mkdocs server to preview your PR branch. This works really well - auto-updating as you type, etc.


### Installing locally

Pure python. See the Github workflow file for the authoritative package list you should install.


