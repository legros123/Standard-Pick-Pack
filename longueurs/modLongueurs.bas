Attribute VB_Name = "modLongueurs"
Option Explicit

' Bouton METTRE À JOUR de l'onglet Suivi.
' Interroge LOGYS (Oracle) avec les emplacements de l'onglet Paramètres (masqué),
' réécrit le tableau tblDetail de l'onglet Détail et horodate la mise à jour.
' La chaîne de connexion est dans Paramètres!D6 (pas dans le code).

Private Const FEUIL_PARAM As String = "Paramètres"
Private Const FEUIL_DETAIL As String = "Détail"
Private Const TABLE_DETAIL As String = "tblDetail"
Private Const NB_COLS As Long = 12
Private Const PREMIERE_LIGNE_EMP As Long = 4
Private Const DERNIERE_LIGNE_EMP As Long = 18
Private Const CELL_JOURS_RELIQUAT As String = "D4"
Private Const CELL_HORODATAGE As String = "D5"
Private Const CELL_CONNEXION As String = "D6"

Public Sub MAJ_Longueurs()
    Dim calcPrev As XlCalculation
    Dim wsP As Worksheet
    Dim lo As ListObject
    Dim cn As Object, rs As Object
    Dim listeEmp As String, cnx As String
    Dim nbJours As Long, n As Long, i As Long, j As Long
    Dim brut As Variant, sortie() As Variant

    calcPrev = Application.Calculation
    On Error GoTo Erreur
    Application.ScreenUpdating = False
    Application.Cursor = xlWait
    Application.Calculation = xlCalculationManual

    Set wsP = ThisWorkbook.Worksheets(FEUIL_PARAM)
    Set lo = ThisWorkbook.Worksheets(FEUIL_DETAIL).ListObjects(TABLE_DETAIL)
    listeEmp = ListeEmplacements(wsP)
    If Len(listeEmp) = 0 Then
        MsgBox "Aucun emplacement renseigné dans l'onglet Paramètres.", vbExclamation, "Mise à jour"
        GoTo Sortie
    End If
    nbJours = 7
    If IsNumeric(wsP.Range(CELL_JOURS_RELIQUAT).Value2) Then nbJours = CLng(wsP.Range(CELL_JOURS_RELIQUAT).Value2)
    cnx = CStr(wsP.Range(CELL_CONNEXION).Value2)

    ' Lecture Oracle
    Set cn = CreateObject("ADODB.Connection")
    cn.ConnectionTimeout = 15
    cn.CommandTimeout = 120
    cn.Open cnx
    Set rs = cn.Execute(RequeteSQL(listeEmp, nbJours))
    If Not rs.EOF Then
        brut = rs.GetRows()                 ' (colonne, ligne)
        n = UBound(brut, 2) + 1
    End If
    rs.Close: cn.Close

    ' Vidage puis réécriture du tableau Détail
    If Not lo.DataBodyRange Is Nothing Then lo.DataBodyRange.ClearContents
    lo.Resize lo.HeaderRowRange.Resize(IIf(n = 0, 2, n + 1))
    If n > 0 Then
        ReDim sortie(1 To n, 1 To NB_COLS)
        For i = 1 To n
            For j = 1 To NB_COLS
                sortie(i, j) = brut(j - 1, i - 1)
            Next j
        Next i
        lo.DataBodyRange.Value = sortie
    End If
    FormatsDetail lo

    wsP.Range(CELL_HORODATAGE).Value = Now

Sortie:
    Application.Calculation = calcPrev
    Application.Cursor = xlDefault
    Application.ScreenUpdating = True
    Exit Sub
Erreur:
    MsgBox "La mise à jour a échoué (réseau ou base LOGYS indisponible ?)" & vbLf & vbLf & _
           "Erreur " & Err.Number & " : " & Err.Description, vbExclamation, "Mise à jour"
    Resume Sortie
End Sub

Private Sub FormatsDetail(ByVal lo As ListObject)
    If lo.DataBodyRange Is Nothing Then Exit Sub
    lo.ListColumns("DATE_MAJ").DataBodyRange.NumberFormat = "dd/mm hh:mm"
    lo.ListColumns("MAJ_LE").DataBodyRange.NumberFormat = "dd/mm/yyyy hh:mm"
    lo.ListColumns("ATTENTE_MIN").DataBodyRange.NumberFormat = "0"
End Sub

' 'EMP1', 'EMP2', ... à partir de la colonne A de Paramètres
Private Function ListeEmplacements(ByVal wsP As Worksheet) As String
    Dim v As Variant, i As Long, s As String, e As String
    v = wsP.Range(wsP.Cells(PREMIERE_LIGNE_EMP, 1), wsP.Cells(DERNIERE_LIGNE_EMP, 1)).Value2
    For i = 1 To UBound(v, 1)
        e = Trim$(CStr(v(i, 1)))
        If Len(e) > 0 Then
            If Len(s) > 0 Then s = s & ", "
            s = s & "'" & Replace(e, "'", "''") & "'"
        End If
    Next i
    ListeEmplacements = s
End Function

Private Function RequeteSQL(ByVal listeEmp As String, ByVal nbJours As Long) As String
    Dim s As String
    s = "select c.NUM_CONT CONTENANT, c.NUM_ART ARTICLE, c.EMP_PREP EMPLACEMENT, c.STYP_CONT TYPE_CONT, " & _
        "c.NB_LIG_PREV LIG_PREV, c.NB_LIG_TERM LIG_TERM, c.ETAT_CONT ETAT, " & _
        "case when c.ETAT_CONT = 'PREP' and c.NUM_CONT_RGP is null then 'A FLASHER' else 'FLASHEE' end STATUT, " & _
        "case when c.DAT_MAJ >= trunc(sysdate) then 'JOUR' else 'RELIQUAT' end JOUR, " & _
        "c.DAT_MAJ DATE_MAJ, round((sysdate - c.DAT_MAJ) * 1440) ATTENTE_MIN, sysdate MAJ_LE "
    s = s & "from contenant c " & _
        "where c.TYP_CONT = 'PREP' and c.STYP_CONT in ('VRAC', 'LONG') " & _
        "and c.EMP_PREP in (" & listeEmp & ") " & _
        "and (c.DAT_MAJ >= trunc(sysdate) " & _
        "or (c.ETAT_CONT = 'PREP' and c.NUM_CONT_RGP is null and c.DAT_MAJ >= trunc(sysdate) - " & nbJours & ")) " & _
        "order by 8, 10"
    RequeteSQL = s
End Function
