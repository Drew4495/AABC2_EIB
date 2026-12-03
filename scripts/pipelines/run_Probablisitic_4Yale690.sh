#!/bin/bash
#$ -S /bin/bash
#SBATCH -A CIS210072P
#SBATCH -t 24:00:00
#SBATCH -p RM-shared
#SBATCH -N 1
#SBATCH --ntasks-per-node 1

# this script is alsmost same as run_Probablisitic_4BN_weighted_Feb14_2025.sh 
# except this script is for Yale690 atlas
# while the run_Probablisitic_4BN_weighted_Feb14_2025.sh is for BN242 (a modified atlas)


PATH=/ocean/projects/cis210072p/liz119/code/freesurfer/bin:/ocean/projects/cis210072p/liz119/code/freesurfer/fsfast/bin:/ocean/projects/cis210072p/liz119/code/freesurfer/tktools:/ocean/projects/cis210072p/liz119/code/fsl/bin:/ocean/projects/cis210072p/liz119/code/freesurfer/mni/bin:/ocean/projects/cis210072p/liz119/code/fsl/bin:/ocean/projects/cis210072p/liz119/code/freesurfer/bin:/ocean/projects/cis210072p/liz119/code/freesurfer/fsfast/bin:/ocean/projects/cis210072p/liz119/code/freesurfer/tktools:/ocean/projects/cis210072p/liz119/code/freesurfer/mni/bin:/jet/home/liz119/.local/bin:/jet/home/liz119/bin:/opt/packages/allocations/bin:/usr/local/bin:/usr/bin:/usr/local/sbin:/usr/sbin:/bin:/opt/packages/interact/bin:/opt/puppetlabs/bin:/ocean/projects/cis210072p/liz119/code/gradunwarp/bin:/ocean/projects/cis210072p/liz119/code/fsl/bin
export LD_LIBRARY_PATH=:/usr/lib64
export LD_LIBRARY_PATH=:/usr/local/OpenBLAS/lib
export LD_LIBRARY_PATH=:/usr/local/cuda-10.0/lib
FSLDIR=/ocean/projects/cis210072p/liz119/code/fsl
. /ocean/projects/cis210072p/liz119/code/fsl/etc/fslconf/fsl.sh
#set -x # enable displaying each line of scripts before executing it
set +x # disable displaying each line

export LD_LIBRARY_PATH=/lib64:/lib:/usr/lib64:/usr/lib:$LD_LIBRARY_PATH
export FREESURFER_HOME="/ocean/projects/cis210072p/liz119/code/freesurfer"
#export SUBJECTS_DIR=/ocean/projects/cis210072p/liz119/ADNID/output/T1_parcellation
source $FREESURFER_HOME/SetUpFreeSurfer.sh


export FSLDIR="/ocean/projects/cis210072p/liz119/code/fsl"
    . ${FSLDIR}/etc/fslconf/fsl.sh

subj_id=${1}
#This script processes DTI images using FSL tools
# dti_3_tract.sh <dti>
#  dti  : diffusion image (4D NIfTI img.nii.gz with img.bvec, img.bval)
#Processing steps
# 	1: BEDPOST
# 	2: PROBTRACKX
#   5: QUANTIFY FIBERS

#For details on FSL scripting see
#http://fsl.fmrib.ox.ac.uk/fslcourse/lectures/scripting/all.htm 
# 
# ./dti_3_tract.sh "DTIA_LM1001" 


###### prepare registration ############
working_folder=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/ProbtrackX_new_tmp_Yale690

[ -d ${working_folder} ] && rm -rf ${working_folder} 2>/dev/null
mkdir -p ${working_folder}


############## registration ##############
bedpostx_folder=/ocean/projects/cis210072p/liz119/VA/BN246/BedPostX/${subj_id}.bedpostX

fa=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/tmp/DTI_FA.nii.gz
md=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/tmp/DTI_MD.nii.gz
ad=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/tmp/DTI_L1.nii.gz
L2=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/tmp/DTI_L2.nii.gz
L3=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/tmp/DTI_L3.nii.gz
rd=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/tmp/DTI_RD.nii.gz

#RD=(λ2+λ3)/2
fslmaths ${L2} -add ${L3} -div 2 ${rd}



# Put binarized wm filenames into txt file
fslmaths ${fa} -thr 0.18 -bin ${working_folder}/WM_mask.nii.gz
ls -1 ${working_folder}/WM_mask.nii.gz > ${working_folder}/waypoints.txt

echo
echo "~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~"
echo "PROBTRACKX"
##################### Generating Seeds ########################
seedlist=${working_folder}/seeds.txt
ROI_dir=${working_folder}/ROIs
[ -f $seedlist ] && rm $seedlist
[ -d $ROI_dir ] && rm -rf $ROI_dir 2>/dev/null
mkdir -p $ROI_dir	

FA_map_dir=${working_folder}/FA_ROIs
MD_map_dir=${working_folder}/MD_ROIs
AD_map_dir=${working_folder}/AD_ROIs
RD_map_dir=${working_folder}/RD_ROIs
track_dir=${working_folder}/tracks
[ -d $FA_map_dir ] && rm -rf $FA_map_dir 2>/dev/null
mkdir -p $FA_map_dir	

[ -d $MD_map_dir ] && rm -rf $MD_map_dir 2>/dev/null
mkdir -p $MD_map_dir	

[ -d $AD_map_dir ] && rm -rf $AD_map_dir 2>/dev/null
mkdir -p $AD_map_dir	

[ -d $RD_map_dir ] && rm -rf $RD_map_dir 2>/dev/null
mkdir -p $RD_map_dir	

[ -d $track_dir ] && rm -rf $track_dir 2>/dev/null
mkdir -p $track_dir

#----------------------------------------------------
template_roiWThr=/ocean/projects/cis210072p/liz119/VA/BN246/QC/${subj_id}/Yale_atlas_in_FA.nii.gz #FA-thresholded region of interest warped to DTI
num_of_ROI=690
for i in $( seq -w 1 ${num_of_ROI} ); do
	maski=${ROI_dir}/$i
	fslmaths $template_roiWThr -thr $i -uthr $i -bin $maski -odt char
	fslmaths ${fa} -mul $maski ${FA_map_dir}/$i
	fslmaths ${md} -mul $maski ${MD_map_dir}/$i
	fslmaths ${ad} -mul $maski ${AD_map_dir}/$i
	fslmaths ${rd} -mul $maski ${RD_map_dir}/$i
	mu=$(fslstats $maski -M)
	if awk -v x=$mu -v y=0 'BEGIN { exit (x > y) ? 0 : 1 }'; then   
	    printf "%s\n" "$maski" >> $seedlist
	else
	   rm ${maski}.nii*
	   rm ${FA_map_dir}/${i}.nii*
	   rm ${MD_map_dir}/${i}.nii*
	   rm ${AD_map_dir}/${i}.nii*
	   rm ${RD_map_dir}/${i}.nii*	   
	fi
done
#----------------------------------------------------



# setup probtrackx
bed_dir=/ocean/projects/cis210072p/liz119/VA/BN246/BedPostX/${subj_id}
#TODO: Determine optimum number of jobs
#n_jobs=1
num_samples=1000 # all other subjects set to 500, for 073_D_3086 is 1000
SS=500 # all other subjects set to 200, for 073_D_3086 is 500
brain_mask=${bedpostx_folder}/nodif_brain_mask
merged=${bedpostx_folder}/merged
prob_opts="-s $merged -m $brain_mask --opd --pd -l -c 0.2 --distthresh=0"
prob_dir=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/probtrackx_Yale
rm -rf $prob_dir 2>/dev/null
mkdir $prob_dir
mkdir $prob_dir/logs
tmp_dir=$prob_dir/tmp
START=$(date +%s)
# for each seed region...
while read seed_mask; do
    echo " - tracking from seed_mask: $seed_mask"
    # create a temporary staging area and set parameters
    rm -rf $tmp_dir 2>/dev/null
    mkdir $tmp_dir
    vox_count=$(fslstats $seed_mask -V | cut -d ' ' -f1)
    #TODO: handle case where num_samples % n_jobs != 1
#    samples_per_run=$(( $num_samples / $n_jobs ))
    #TODO: est time should be based on voxels * samples_per_run
#    est_time=1
#    est_time2=2
    # write each proposed job as a line in the command file
#    for j_idx in $(seq -w 1 $n_jobs); do
#        echo "${FSLDIR}/bin/probtrackx2 -x $seed_mask --dir=$tmp_dir --forcedir -o $j_idx -P $samples_per_run -S 200 --avoid=${working_folder}/anat/ventricles_2FA.nii.gz $prob_opts" >> $tmp_dir/commands.txt
#    done
#    echo "${FSLDIR}/bin/probtrackx2 -x $seed_mask --dir=$prob_dir --forcedir -o $seed_mask -P $num_samples -S 200 --avoid=${working_folder}/anat/ventricles_2FA.nii.gz $prob_opts" >> $prob_dir/commands.txt
#    probtrackxid=`${FSLDIR}/bin/fsl_sub -l $prob_dir/logs -N probtrackx -T $est_time -t $tmp_dir/commands.txt`
#    sentinelid=`${FSLDIR}/bin/fsl_sub -l $prob_dir/logs -j $probtrackxid -T $est_time2 -N sentinel touch $tmp_dir/complete`


#	/ocean/projects/cis210072p/liz119/code/fsl/bin/probtrackx2 -x $seed_mask --dir=$tmp_dir --forcedir -o 1 -P ${num_samples} -S ${SS} --avoid=${working_folder}/anat/ventricles_2FA.nii.gz -s ${merged} -m ${brain_mask} --opd --pd -l -c 0.2 --distthresh=0 -o fdt_paths

	/ocean/projects/cis210072p/liz119/code/fsl/bin/probtrackx2 -x $seed_mask --dir=$tmp_dir --forcedir -o 1 -P ${num_samples} -S ${SS} -s ${merged} -m ${brain_mask} --opd --pd -l -c 0.2 --distthresh=0 -o fdt_paths


    # merge the temporary fdt's into a single fdt
    fdt_out=$prob_dir/`basename $seed_mask`
    fslmaths $template_roiWThr -mul 0 $fdt_out
    #fslmaths $fa -mul 0 $fdt_out
	
    fslmaths $fdt_out -add $tmp_dir/fdt_paths $fdt_out

    # remove the temporary staging space
    rm -rf $tmp_dir 2>/dev/null
done < $seedlist
END=$(date +%s)
DIFF=$(( $END - $START ))
echo ".........."
echo "PROBTRACKX took $DIFF seconds"


echo
echo "~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~"
echo "3) QUANTIFICATION: Count Fibers"
output_folder=/ocean/projects/cis210072p/liz119/VA/BN246/${subj_id}/ProbtrackX_output_Yale_Dec_2025
mkdir ${output_folder}
fiber_count_mat_file=${output_folder}/${subj_id}_fiber_count.txt
density_mat_file=${output_folder}/${subj_id}_density.txt
fiber_count_ROI_file=${output_folder}/${subj_id}_fiber_count_ROI.txt

fiber_count_wFA=${output_folder}/${subj_id}_fiber_count_wFA.txt
fiber_count_wMD=${output_folder}/${subj_id}_fiber_count_wMD.txt
fiber_count_wAD=${output_folder}/${subj_id}_fiber_count_wAD.txt
fiber_count_wRD=${output_folder}/${subj_id}_fiber_count_wRD.txt


rm ${fiber_count_mat_file}
rm ${density_mat_file}
rm ${fiber_count_ROI_file}
rm ${fiber_count_wFA}
rm ${fiber_count_wMD}
rm ${fiber_count_wAD}
rm ${fiber_count_wRD}


unset fiber_count_mat
unset density_mat
unset fiber_count_ROI
unset fa_weighted_mat
unset md_weighted_mat
unset ad_weighted_mat
unset rd_weighted_mat

declare -A fiber_count_mat
declare -A density_mat
declare -A fiber_count_ROI
declare -A fa_weighted_mat
declare -A md_weighted_mat
declare -A ad_weighted_mat
declare -A rd_weighted_mat

START=$(date +%s)
for i in $( seq -w 1 ${num_of_ROI}); do
    echo " - populating row($i)"
    i_fdt=$prob_dir/$i
    i_mask=$ROI_dir/$i
	i_fa=$FA_map_dir/$i  # FA map for ROI i
	i_md=$MD_map_dir/$i  # MD map for ROI i
	i_ad=$AD_map_dir/$i  # AD map for ROI i
	i_rd=$RD_map_dir/$i  # RD map for ROI i
	
    if [ `imtest $i_fdt` = 1 ]; then
        i_exists=1
        i_nvox=$(fslstats $i_mask -V | cut -d ' ' -f1)
    else
        i_exists=0
    fi
	
	fiber_count_ROI[$i]=$i_nvox
	
	fdt_out_i=$prob_dir/`basename $i_fdt`
	echo ${fdt_out_i}
    for j in $( seq -w $i ${num_of_ROI} ); do
        j_fdt=$prob_dir/$j
        j_mask=$ROI_dir/$j
		j_fa=$FA_map_dir/$j  # FA map for ROI j
		j_md=$MD_map_dir/$j  # MD map for ROI j
		j_ad=$AD_map_dir/$j  # AD map for ROI j
		j_rd=$RD_map_dir/$j  # RD map for ROI j
		fdt_out_j=$prob_dir/`basename $j_fdt`	
		echo ${fdt_out_j}
        if [ $i -ne $j ] && [ $i_exists = 1 ] && [ `imtest $j_fdt` = 1 ]; then
            j_nvox=$(fslstats $j_mask -V | cut -d ' ' -f1)
			
			
			# Generate a mask for streamlines connecting ROI i and ROI j
			ij_mask=$track_dir/${i}_to_${j}_mask.nii.gz
			fslmaths $i_mask -add $j_mask -bin $ij_mask
			
			
			# Create streamline masks from probtrackx output
            ij_streamline_mask=$track_dir/${i}_to_${j}_streamlines.nii.gz
            ji_streamline_mask=$track_dir/${j}_to_${i}_streamlines.nii.gz
			
			# Apply the mask to fdt_paths to extract only the relevant streamlines
			fslmaths $fdt_out_i -mas $ij_mask $ij_streamline_mask
			fslmaths $fdt_out_j -mas $ij_mask $ji_streamline_mask
					
			
			# Compute mean FA/MD/AD/RD along streamlines (not just in ROIs)
            ij_mean_FA=$(fslstats $i_fa -k $ij_streamline_mask -M 2>/dev/null)
            ji_mean_FA=$(fslstats $j_fa -k $ji_streamline_mask -M 2>/dev/null)
			ij_mean_MD=$(fslstats $i_md -k $ij_streamline_mask -M 2>/dev/null)
            ji_mean_MD=$(fslstats $j_md -k $ji_streamline_mask -M 2>/dev/null)
			ij_mean_AD=$(fslstats $i_ad -k $ij_streamline_mask -M 2>/dev/null)
            ji_mean_AD=$(fslstats $j_ad -k $ji_streamline_mask -M 2>/dev/null)
			ij_mean_RD=$(fslstats $i_rd -k $ij_streamline_mask -M 2>/dev/null)
            ji_mean_RD=$(fslstats $j_rd -k $ji_streamline_mask -M 2>/dev/null)
			
			# Compute streamline count
            ij_mean=$(fslstats $i_fdt -k $j_mask -M 2>/dev/null)
            ji_mean=$(fslstats $j_fdt -k $i_mask -M 2>/dev/null)
            
            ij_sum=$(printf "%0.f" $(echo "$ij_mean * $j_nvox" | bc -l))
            ji_sum=$(printf "%0.f" $(echo "$ji_mean * $i_nvox" | bc -l))
            
            fiber_count=$(( $ij_sum + $ji_sum ))
			normalizing_factor=$( echo "( $i_nvox + $j_nvox ) * ( $num_samples + 1 )" | bc -l )
            density=$( awk "BEGIN {printf \"%e\", $fiber_count/$normalizing_factor}" )
			
			# Compute FA/MD/AD/RD-weighted streamline count
            ij_weighted_sum=$(printf "%0.f" $(echo "$ij_sum * $ij_mean_FA" | bc -l))
            ji_weighted_sum=$(printf "%0.f" $(echo "$ji_sum * $ji_mean_FA" | bc -l))
            FA_weighted_count_tmp=$(( $ij_weighted_sum + $ji_weighted_sum ))
			FA_weighted_count=$( awk "BEGIN {printf \"%e\", $FA_weighted_count_tmp/$normalizing_factor}" )
			
			ij_weighted_sum=$(printf "%0.f" $(echo "$ij_sum * $ij_mean_MD" | bc -l))
            ji_weighted_sum=$(printf "%0.f" $(echo "$ji_sum * $ji_mean_MD" | bc -l))
            MD_weighted_count_tmp=$(( $ij_weighted_sum + $ji_weighted_sum ))
			MD_weighted_count=$( awk "BEGIN {printf \"%e\", $MD_weighted_count_tmp/$normalizing_factor}" )
			
			ij_weighted_sum=$(printf "%0.f" $(echo "$ij_sum * $ij_mean_AD" | bc -l))
            ji_weighted_sum=$(printf "%0.f" $(echo "$ji_sum * $ji_mean_AD" | bc -l))
            AD_weighted_count_tmp=$(( $ij_weighted_sum + $ji_weighted_sum ))
			AD_weighted_count=$( awk "BEGIN {printf \"%e\", $AD_weighted_count_tmp/$normalizing_factor}" )
			
			ij_weighted_sum=$(printf "%0.f" $(echo "$ij_sum * $ij_mean_RD" | bc -l))
            ji_weighted_sum=$(printf "%0.f" $(echo "$ji_sum * $ji_mean_RD" | bc -l))
            RD_weighted_count_tmp=$(( $ij_weighted_sum + $ji_weighted_sum ))
			RD_weighted_count=$( awk "BEGIN {printf \"%e\", $RD_weighted_count_tmp/$normalizing_factor}" )

        else
            fiber_count=0
            density=$(printf "%e" 0)
			FA_weighted_count=$(printf "%e" 0)
			MD_weighted_count=$(printf "%e" 0)
			AD_weighted_count=$(printf "%e" 0)
			RD_weighted_count=$(printf "%e" 0)		
        fi
        fiber_count_mat[$i,$j]=$fiber_count
        fiber_count_mat[$j,$i]=$fiber_count
        density_mat[$i,$j]=$density
        density_mat[$j,$i]=$density
		fa_weighted_mat[$i,$j]=$FA_weighted_count
		fa_weighted_mat[$j,$i]=$FA_weighted_count
		md_weighted_mat[$i,$j]=$MD_weighted_count
		md_weighted_mat[$j,$i]=$MD_weighted_count
		ad_weighted_mat[$i,$j]=$AD_weighted_count
		ad_weighted_mat[$j,$i]=$AD_weighted_count
		rd_weighted_mat[$i,$j]=$RD_weighted_count
		rd_weighted_mat[$j,$i]=$RD_weighted_count		
    done
done
# write out matrices
echo " - writing out matrices"
for i in $( seq -w 1 ${num_of_ROI} ); do
	printf "%d " ${fiber_count_ROI[$i]} >> $fiber_count_ROI_file
    for j in $( seq -w 1 ${num_of_ROI} ); do
        printf "%d " ${fiber_count_mat[$i,$j]} >> $fiber_count_mat_file
        printf "%e " ${density_mat[$i,$j]} >> $density_mat_file
		
		printf "%e " ${fa_weighted_mat[$i,$j]} >> $fiber_count_wFA
		printf "%e " ${md_weighted_mat[$i,$j]} >> $fiber_count_wMD
		printf "%e " ${ad_weighted_mat[$i,$j]} >> $fiber_count_wAD
		printf "%e " ${rd_weighted_mat[$i,$j]} >> $fiber_count_wRD
    done
	printf "\n" >> $fiber_count_ROI_file
    printf "\n" >> $fiber_count_mat_file
    printf "\n" >> $density_mat_file
	printf "\n" >> $fiber_count_wFA
	printf "\n" >> $fiber_count_wMD
	printf "\n" >> $fiber_count_wAD
	printf "\n" >> $fiber_count_wRD	
done
# remove trailing whitespace at the end of each matrix row
sed -i 's/ $//g' $fiber_count_ROI_file
sed -i 's/ $//g' $fiber_count_mat_file
sed -i 's/ $//g' $density_mat_file

sed -i 's/ $//g' $fiber_count_wFA
sed -i 's/ $//g' $fiber_count_wMD
sed -i 's/ $//g' $fiber_count_wAD
sed -i 's/ $//g' $fiber_count_wRD


END=$(date +%s)
DIFF=$(( $END - $START ))
echo ".........."
echo "QUANTIFICATION took $DIFF seconds"
echo

mkdir /ocean/projects/cis210072p/liz119/VA/BN246/final_network_Yale_Dec_2025/
cp ${output_folder}/*.txt /ocean/projects/cis210072p/liz119/VA/BN246/final_network_Yale_Dec_2025/
exit 0
